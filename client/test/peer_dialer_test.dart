import 'dart:math';

import 'package:registry_client/registry_client.dart';
import 'package:test/test.dart';

import 'support/peers.dart';

void main() {
  group('reconnect policy', () {
    test('the delay doubles and stops at the cap', () {
      const policy = ReconnectPolicy(jitter: 0);
      final delays = [
        for (var i = 0; i < 8; i++) policy.delayFor(i, Random(1)).inSeconds,
      ];
      expect(delays, [1, 2, 4, 8, 16, 16, 16, 16]);
    });

    test('jitter stays inside its bounds and never passes the cap', () {
      const policy = ReconnectPolicy();
      final random = Random(42);
      for (var attempt = 0; attempt < 200; attempt++) {
        final delay = policy.delayFor(attempt, random);
        expect(
          delay <= const Duration(milliseconds: 19200),
          isTrue,
          reason: 'attempt $attempt gave $delay',
        );
        expect(
          delay >= const Duration(milliseconds: 800),
          isTrue,
          reason: 'attempt $attempt gave $delay',
        );
      }
    });

    test('a huge attempt number does not overflow', () {
      const policy = ReconnectPolicy(jitter: 0);
      expect(policy.delayFor(1 << 40, Random(1)), const Duration(seconds: 16));
    });

    test('the default budget outlasts the 60 second keepalive timeout', () {
      const policy = ReconnectPolicy();
      expect(
        policy.giveUpAfter > peerSilenceTimeout + handshakeTimeout,
        isTrue,
      );
    });
  });

  group('dialer', () {
    test('it keeps retrying past 60 seconds before giving up', () async {
      final clock = FakeClock();
      var lookups = 0;
      final dialer = PeerDialer(
        sessions: SessionTable(),
        handshake: fakeDialerHandshake('alice'),
        lookup: (_) async {
          lookups++;
          return null;
        },
        sleep: clock.sleep,
        now: clock.now,
        random: Random(7),
      );

      await expectLater(
        dialer.connect('bob'),
        throwsA(isA<PeerUnreachableException>()),
      );
      expect(clock.slept > peerSilenceTimeout, isTrue);
      expect(clock.slept <= const ReconnectPolicy().giveUpAfter, isTrue);
      expect(lookups, clock.sleeps + 1);
    });

    test('a lookup that throws is retried, not surfaced', () async {
      final clock = FakeClock();
      var calls = 0;
      final dialer = PeerDialer(
        sessions: SessionTable(),
        handshake: fakeDialerHandshake('alice'),
        lookup: (_) async {
          calls++;
          throw const ProtocolException('registry down');
        },
        sleep: clock.sleep,
        now: clock.now,
        random: Random(7),
      );

      await expectLater(
        dialer.connect('bob'),
        throwsA(isA<PeerUnreachableException>()),
      );
      expect(calls > 5, isTrue);
    });

    test('an invalid published address is retried, not dialed', () async {
      final clock = FakeClock();
      final dialer = PeerDialer(
        sessions: SessionTable(),
        handshake: fakeDialerHandshake('alice'),
        lookup: (_) async => const PeerAddress(host: '', port: 0),
        sleep: clock.sleep,
        now: clock.now,
        random: Random(7),
      );

      await expectLater(
        dialer.connect('bob'),
        throwsA(isA<PeerUnreachableException>()),
      );
    });

    test('two connects to the same contact share one attempt', () async {
      final clock = FakeClock();
      var lookups = 0;
      final dialer = PeerDialer(
        sessions: SessionTable(),
        handshake: fakeDialerHandshake('alice'),
        lookup: (_) async {
          lookups++;
          return null;
        },
        policy: const ReconnectPolicy(giveUpAfter: Duration(seconds: 3)),
        sleep: clock.sleep,
        now: clock.now,
        random: Random(7),
      );

      final first = dialer.connect('bob');
      final second = dialer.connect('bob');
      expect(identical(first, second), isTrue);
      await expectLater(first, throwsA(isA<PeerUnreachableException>()));
      await expectLater(second, throwsA(isA<PeerUnreachableException>()));
      expect(lookups, clock.sleeps + 1);
    });
  });
}
