import 'dart:async';

import 'package:registry_client/registry_client.dart';
import 'package:test/test.dart';

import 'support/peers.dart';

void main() {
  group('session table', () {
    test('a contact can be reserved once', () {
      final table = SessionTable();
      expect(table.reserve('alice'), isTrue);
      expect(table.reserve('alice'), isFalse);
      expect(table.reserve('bob'), isTrue);
    });

    test('a cancelled reservation frees the contact', () {
      final table = SessionTable();
      table.reserve('alice');
      table.cancelReservation('alice');
      expect(table.isTaken('alice'), isFalse);
      expect(table.reserve('alice'), isTrue);
    });

    test('a session needs a reservation', () async {
      final (dialer, _, dispose) = await connectedPair();
      addTearDown(dispose);
      expect(
        () => PeerSession.open(
          keys: fakeSessionKeys(),
          contactId: 'alice',
          role: PeerRole.dialer,
          connection: dialer,
          table: SessionTable(),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('cancelling a reservation never removes an open session', () async {
      final (dialer, _, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('alice');
      final session = PeerSession.open(
        keys: fakeSessionKeys(),
        contactId: 'alice',
        role: PeerRole.dialer,
        connection: dialer,
        table: table,
      );
      addTearDown(session.close);
      table.cancelReservation('alice');
      expect(table['alice'], same(session));
    });
  });

  group('open session', () {
    test('closing a session wipes its keys', () async {
      final (dialer, _, dispose) = await connectedPair();
      addTearDown(dispose);
      final keys = fakeSessionKeys();
      final session = PeerSession.open(
        keys: keys,
        contactId: 'alice',
        role: PeerRole.dialer,
        connection: dialer,
        table: SessionTable()..reserve('alice'),
      );
      expect(session.keys, same(keys));

      await session.close();

      for (final bytes in [keys.sendKey, keys.receiveKey, keys.sessionId]) {
        expect(bytes.every((byte) => byte == 0), isTrue);
      }
    });

    test('message and ack are delivered, keepalive is not', () async {
      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeSessionKeys(),
        contactId: 'bob',
        role: PeerRole.listener,
        connection: listener,
        table: table,
      );
      addTearDown(session.close);
      final received = <FrameType>[];
      session.frames.listen((frame) => received.add(frame.type));

      await dialer.send(FrameType.keepalive, const <int>[]);
      await dialer.send(FrameType.message, List<int>.filled(92, 1));
      await dialer.send(FrameType.ack, List<int>.filled(92, 2));

      await eventually(() => received.length == 2);
      expect(received, [FrameType.message, FrameType.ack]);
    });

    test('a handshake frame after the session is open closes it', () async {
      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeSessionKeys(),
        contactId: 'bob',
        role: PeerRole.listener,
        connection: listener,
        table: table,
      );

      await dialer.send(FrameType.handshake, List<int>.filled(36, 0));

      await session.done.timeout(const Duration(seconds: 2));
      expect(session.isClosed, isTrue);
      expect(table.isTaken('bob'), isFalse);
    });

    test('only message and ack can be sent by the layer above', () async {
      final (dialer, _, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeSessionKeys(),
        contactId: 'bob',
        role: PeerRole.dialer,
        connection: dialer,
        table: table,
      );
      addTearDown(session.close);
      expect(
        () => session.send(FrameType.keepalive, const <int>[]),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => session.send(FrameType.handshake, List<int>.filled(36, 0)),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('sends from several callers at once all arrive', () async {
      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeSessionKeys(),
        contactId: 'bob',
        role: PeerRole.dialer,
        connection: dialer,
        table: table,
      );
      addTearDown(session.close);

      await Future.wait([
        for (var i = 0; i < 20; i++)
          session.send(FrameType.message, List<int>.filled(92, i)),
      ]);

      for (var i = 0; i < 20; i++) {
        final frame = await listener.next();
        expect(frame!.payload.first, i);
      }
    });

    test('the peer closing ends the session and frees the contact', () async {
      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeSessionKeys(),
        contactId: 'bob',
        role: PeerRole.listener,
        connection: listener,
        table: table,
      );

      await dialer.close();

      await session.done.timeout(const Duration(seconds: 2));
      expect(table.isTaken('bob'), isFalse);
    });

    test('sending on a closed session fails', () async {
      final (dialer, _, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeSessionKeys(),
        contactId: 'bob',
        role: PeerRole.dialer,
        connection: dialer,
        table: table,
      );
      await session.close();
      expect(
        session.send(FrameType.message, List<int>.filled(92, 0)),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('keepalive', () {
    test('an idle session sends a keepalive', () async {
      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeSessionKeys(),
        contactId: 'bob',
        role: PeerRole.dialer,
        connection: dialer,
        table: table,
        keepaliveEvery: const Duration(milliseconds: 50),
      );
      addTearDown(session.close);

      final frame = await listener.next().timeout(const Duration(seconds: 2));
      expect(frame!.type, FrameType.keepalive);
    });

    test('a silent peer is treated as gone', () async {
      final (_, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeSessionKeys(),
        contactId: 'bob',
        role: PeerRole.listener,
        connection: listener,
        table: table,
        silenceTimeout: const Duration(milliseconds: 150),
      );

      await session.done.timeout(const Duration(seconds: 2));
      expect(table.isTaken('bob'), isFalse);
    });

    test('keepalives from the peer keep the session open', () async {
      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeSessionKeys(),
        contactId: 'bob',
        role: PeerRole.listener,
        connection: listener,
        table: table,
        silenceTimeout: const Duration(milliseconds: 200),
      );
      addTearDown(session.close);

      for (var i = 0; i < 8; i++) {
        await dialer.send(FrameType.keepalive, const <int>[]);
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      expect(session.isClosed, isFalse);
    });
  });
}
