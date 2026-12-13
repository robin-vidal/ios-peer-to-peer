import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:registry_client/registry_client.dart';
import 'package:test/test.dart';

import 'support/peers.dart';

Future<PeerListener> startBob(
  SessionTable sessions,
  List<PeerSession> opened, {
  Duration timeout = handshakeTimeout,
  ListenerHandshake? handshake,
}) async {
  final listener = await PeerListener.bind(
    address: InternetAddress.loopbackIPv4,
    port: 0,
    sessions: sessions,
    handshake: handshake ?? fakeListenerHandshake('bob'),
    onSession: opened.add,
    timeout: timeout,
  );
  addTearDown(listener.close);
  return listener;
}

PeerDialer aliceDialer(
  SessionTable sessions,
  int port,
  FakeClock clock, {
  ReconnectPolicy policy = const ReconnectPolicy(),
}) {
  return PeerDialer(
    sessions: sessions,
    handshake: fakeDialerHandshake('alice'),
    lookup: (_) async => PeerAddress(host: '127.0.0.1', port: port),
    policy: policy,
    sleep: clock.sleep,
    now: clock.now,
    random: Random(3),
  );
}

void main() {
  test('a dialer and a listener open one session each and talk', () async {
    final bobSessions = SessionTable();
    final opened = <PeerSession>[];
    final listener = await startBob(bobSessions, opened);

    final aliceSessions = SessionTable();
    final session = await aliceDialer(
      aliceSessions,
      listener.port,
      FakeClock(),
    ).connect('bob');
    addTearDown(session.close);

    await eventually(() => opened.length == 1);
    addTearDown(opened.single.close);
    expect(session.role, PeerRole.dialer);
    expect(opened.single.role, PeerRole.listener);
    expect(opened.single.contactId, 'alice');
    expect(aliceSessions['bob'], same(session));
    expect(bobSessions['alice'], same(opened.single));

    final received = opened.single.frames.first;
    await session.send(FrameType.message, List<int>.filled(92, 9));
    expect((await received).payload.first, 9);
  });

  test('an open session is returned instead of dialing again', () async {
    final opened = <PeerSession>[];
    final listener = await startBob(SessionTable(), opened);
    final dialer = aliceDialer(SessionTable(), listener.port, FakeClock());

    final first = await dialer.connect('bob');
    addTearDown(first.close);
    final second = await dialer.connect('bob');
    expect(second, same(first));
    await eventually(() => opened.length == 1);
    addTearDown(opened.single.close);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(opened, hasLength(1));
  });

  test('a second session for the same contact is refused and retried',
      () async {
    final bobSessions = SessionTable();
    final opened = <PeerSession>[];
    final listener = await startBob(bobSessions, opened);

    final oldAlice = await aliceDialer(
      SessionTable(),
      listener.port,
      FakeClock(),
    ).connect('bob');
    await eventually(() => opened.length == 1);

    final clock = FakeClock();
    final newAlice = aliceDialer(SessionTable(), listener.port, clock);
    final reconnect = newAlice.connect('bob');

    await eventually(() => clock.sleeps >= 3);
    expect(opened, hasLength(1));

    await oldAlice.close();
    final session = await reconnect.timeout(const Duration(seconds: 10));
    addTearDown(session.close);

    await eventually(() => opened.length == 2);
    addTearDown(opened.last.close);
    expect(opened.first.isClosed, isTrue);
    expect(bobSessions['alice'], same(opened.last));
  });

  test('a refusal that outlasts the budget gives up as unreachable', () async {
    final opened = <PeerSession>[];
    final listener = await startBob(SessionTable(), opened);

    final oldAlice = await aliceDialer(
      SessionTable(),
      listener.port,
      FakeClock(),
    ).connect('bob');
    addTearDown(oldAlice.close);
    await eventually(() => opened.length == 1);
    addTearDown(opened.single.close);

    final clock = FakeClock();
    final newAlice = aliceDialer(
      SessionTable(),
      listener.port,
      clock,
      policy: const ReconnectPolicy(giveUpAfter: Duration(seconds: 70)),
    );

    await expectLater(
      newAlice.connect('bob').timeout(const Duration(seconds: 20)),
      throwsA(isA<PeerUnreachableException>()),
    );
    expect(clock.slept > peerSilenceTimeout, isTrue);
  });

  test('a peer that never completes the handshake is dropped', () async {
    final bobSessions = SessionTable();
    final listener = await startBob(
      bobSessions,
      [],
      timeout: const Duration(milliseconds: 200),
    );

    final silent = FrameConnection(
      await dialPeer(host: InternetAddress.loopbackIPv4, port: listener.port),
    );
    addTearDown(silent.close);

    expect(
      await silent.next().timeout(const Duration(seconds: 2)),
      isNull,
    );
    await eventually(() => listener.pendingHandshakes == 0);
    expect(bobSessions.length, 0);
  });

  test('a handshake that stalls after admitting frees the contact', () async {
    final bobSessions = SessionTable();
    final listener = await startBob(
      bobSessions,
      [],
      timeout: const Duration(milliseconds: 200),
      handshake: (connection, admit) async {
        admit('alice');
        await Completer<void>().future;
        return ('alice', fakeListenerSessionKeys());
      },
    );

    final stalled = FrameConnection(
      await dialPeer(host: InternetAddress.loopbackIPv4, port: listener.port),
    );
    addTearDown(stalled.close);

    await eventually(() => bobSessions.isTaken('alice'));
    await eventually(() => !bobSessions.isTaken('alice'));
    expect(await stalled.next().timeout(const Duration(seconds: 2)), isNull);
  });

  test('a handshake that names a contact it did not admit is refused',
      () async {
    final bobSessions = SessionTable();
    final refusedKeys = fakeListenerSessionKeys();
    final opened = <PeerSession>[];
    final listener = await startBob(
      bobSessions,
      opened,
      handshake: (connection, admit) async {
        admit('alice');
        return ('mallory', refusedKeys);
      },
    );

    final socket = FrameConnection(
      await dialPeer(host: InternetAddress.loopbackIPv4, port: listener.port),
    );
    addTearDown(socket.close);

    expect(await socket.next().timeout(const Duration(seconds: 2)), isNull);
    expect(opened, isEmpty);
    expect(bobSessions.length, 0);
    expect(refusedKeys.sendKey.every((byte) => byte == 0), isTrue);
    expect(refusedKeys.receiveKey.every((byte) => byte == 0), isTrue);
  });

  test('pending handshakes are capped', () async {
    final listener = await startBob(SessionTable(), []);

    final waiting = <FrameConnection>[];
    for (var i = 0; i < maxPendingHandshakes; i++) {
      waiting.add(
        FrameConnection(
          await dialPeer(
            host: InternetAddress.loopbackIPv4,
            port: listener.port,
          ),
        ),
      );
    }
    for (final connection in waiting) {
      addTearDown(connection.close);
    }
    await eventually(
      () => listener.pendingHandshakes == maxPendingHandshakes,
    );

    final extra = FrameConnection(
      await dialPeer(host: InternetAddress.loopbackIPv4, port: listener.port),
    );
    addTearDown(extra.close);
    expect(await extra.next().timeout(const Duration(seconds: 2)), isNull);
    expect(listener.pendingHandshakes, maxPendingHandshakes);
  });

  test('closing the listener drops pending handshakes', () async {
    final listener = await startBob(SessionTable(), []);
    final pending = FrameConnection(
      await dialPeer(host: InternetAddress.loopbackIPv4, port: listener.port),
    );
    addTearDown(pending.close);
    await eventually(() => listener.pendingHandshakes == 1);

    await listener.close();
    expect(await pending.next().timeout(const Duration(seconds: 2)), isNull);
  });
}
