import 'dart:async';
import 'dart:typed_data';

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
          keys: fakeDialerSessionKeys(),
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
        keys: fakeDialerSessionKeys(),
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
      final keys = fakeDialerSessionKeys();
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
      final (dialerConnection, listenerConnection, dispose) =
          await connectedPair();
      addTearDown(dispose);
      final dialerSession = PeerSession.open(
        keys: fakeDialerSessionKeys(),
        contactId: 'bob',
        role: PeerRole.dialer,
        connection: dialerConnection,
        table: SessionTable()..reserve('bob'),
      );
      addTearDown(dialerSession.close);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeListenerSessionKeys(),
        contactId: 'bob',
        role: PeerRole.listener,
        connection: listenerConnection,
        table: table,
      );
      addTearDown(session.close);
      final received = <FrameType>[];
      session.frames.listen((frame) => received.add(frame.type));

      await dialerConnection.send(FrameType.keepalive, const <int>[]);
      await dialerSession.send(FrameType.message, List<int>.filled(92, 1));
      await dialerSession.send(FrameType.ack, List<int>.filled(92, 2));

      await eventually(() => received.length == 2);
      expect(received, [FrameType.message, FrameType.ack]);
    });

    test('a handshake frame after the session is open closes it', () async {
      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeListenerSessionKeys(),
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
        keys: fakeDialerSessionKeys(),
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
        keys: fakeDialerSessionKeys(),
        contactId: 'bob',
        role: PeerRole.dialer,
        connection: dialer,
        table: table,
      );
      addTearDown(session.close);
      final listenerSession = PeerSession.open(
        keys: fakeListenerSessionKeys(),
        contactId: 'alice',
        role: PeerRole.listener,
        connection: listener,
        table: SessionTable()..reserve('alice'),
      );
      addTearDown(listenerSession.close);
      final received = <Frame>[];
      listenerSession.frames.listen(received.add);

      await Future.wait([
        for (var i = 0; i < 20; i++)
          session.send(FrameType.message, List<int>.filled(92, i)),
      ]);

      await eventually(() => received.length == 20);
      for (var i = 0; i < 20; i++) {
        expect(received[i].payload.first, i);
      }
    });

    test('the peer closing ends the session and frees the contact', () async {
      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final table = SessionTable()..reserve('bob');
      final session = PeerSession.open(
        keys: fakeListenerSessionKeys(),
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
        keys: fakeDialerSessionKeys(),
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
        keys: fakeDialerSessionKeys(),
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
        keys: fakeListenerSessionKeys(),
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
        keys: fakeListenerSessionKeys(),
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

  group('frame sealing', () {
    test('a sent frame on the wire is neither the plaintext nor its length',
        () async {
      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final session = PeerSession.open(
        keys: fakeDialerSessionKeys(),
        contactId: 'bob',
        role: PeerRole.dialer,
        connection: dialer,
        table: SessionTable()..reserve('bob'),
      );
      addTearDown(session.close);

      final plaintext = List<int>.filled(92, 0x41);
      await session.send(FrameType.message, plaintext);
      final sealed = (await listener.next())!;

      expect(sealed.payload.length, plaintext.length + 16);
      expect(sealed.payload.sublist(0, 92), isNot(plaintext));
    });

    test('a tampered frame is rejected and the session closes', () async {
      final (captureDialer, captureListener, captureDispose) =
          await connectedPair();
      addTearDown(captureDispose);
      final capturing = PeerSession.open(
        keys: fakeDialerSessionKeys(),
        contactId: 'bob',
        role: PeerRole.dialer,
        connection: captureDialer,
        table: SessionTable()..reserve('bob'),
      );
      addTearDown(capturing.close);
      await capturing.send(FrameType.message, List<int>.filled(92, 7));
      final sealed = (await captureListener.next())!;
      final tampered = Uint8List.fromList(sealed.payload);
      tampered[10] ^= 0xff;

      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final victim = PeerSession.open(
        keys: fakeListenerSessionKeys(),
        contactId: 'bob',
        role: PeerRole.listener,
        connection: listener,
        table: SessionTable()..reserve('bob'),
      );
      final received = <Frame>[];
      victim.frames.listen(received.add);

      await dialer.send(sealed.type, tampered);

      await victim.done.timeout(const Duration(seconds: 2));
      expect(received, isEmpty);
    });

    test('a replayed frame is refused once the counter has moved on',
        () async {
      final (captureDialer, captureListener, captureDispose) =
          await connectedPair();
      addTearDown(captureDispose);
      final capturing = PeerSession.open(
        keys: fakeDialerSessionKeys(),
        contactId: 'bob',
        role: PeerRole.dialer,
        connection: captureDialer,
        table: SessionTable()..reserve('bob'),
      );
      addTearDown(capturing.close);
      await capturing.send(FrameType.message, List<int>.filled(92, 3));
      final sealed = (await captureListener.next())!;

      final (dialer, listener, dispose) = await connectedPair();
      addTearDown(dispose);
      final victim = PeerSession.open(
        keys: fakeListenerSessionKeys(),
        contactId: 'bob',
        role: PeerRole.listener,
        connection: listener,
        table: SessionTable()..reserve('bob'),
      );
      final received = <Frame>[];
      victim.frames.listen(received.add);

      await dialer.send(sealed.type, sealed.payload);
      await eventually(() => received.length == 1);

      await dialer.send(sealed.type, sealed.payload);
      await victim.done.timeout(const Duration(seconds: 2));
      expect(received, hasLength(1));
    });
  });
}
