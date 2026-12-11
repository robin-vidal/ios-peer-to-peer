import 'dart:async';

import 'package:registry_client/registry_client.dart';
import 'package:test/test.dart';

const String bob =
    'bb00000000000000000000000000000000000000000000000000000000000000';
const String carol =
    'cc00000000000000000000000000000000000000000000000000000000000000';

List<int> msgId(int n) => List<int>.filled(32, n);

class Clock {
  DateTime current = DateTime.utc(2026);
  final List<Duration> sleeps = [];

  DateTime now() => current;

  Future<void> sleep(Duration delay) async {
    sleeps.add(delay);
    current = current.add(delay);
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

Future<void> eventually(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('condition not met');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  late Clock clock;
  late Outbox outbox;
  late List<List<String>> sent;
  late bool reachable;
  late int presenceChecks;
  late int idleCalls;

  OutboxFlusher flusher({
    Future<void> Function(String, List<OutboxEntry>)? send,
  }) {
    return OutboxFlusher(
      outbox: outbox,
      isReachable: (_) async {
        presenceChecks++;
        return reachable;
      },
      send: send ??
          (contactId, entries) async {
            sent.add([for (final entry in entries) entry.msgId]);
          },
      onIdle: () async => idleCalls++,
      sleep: clock.sleep,
      now: clock.now,
    );
  }

  setUp(() async {
    clock = Clock();
    outbox = await Outbox.open(store: MemoryOutboxStore(), now: clock.now);
    sent = [];
    reachable = true;
    presenceChecks = 0;
    idleCalls = 0;
  });

  test('a reachable contact gets its queue in order', () async {
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    await outbox.enqueue(contactId: bob, msgId: msgId(2), payload: [2]);

    await flusher().pollOnce();

    expect(sent, hasLength(1));
    expect(sent.single, [
      outbox.entries[0].msgId,
      outbox.entries[1].msgId,
    ]);
    expect(
      outbox.entries.map((e) => e.state).toList(),
      [OutboxState.sent, OutboxState.sent],
    );
  });

  test('an unreachable contact backs off up to the cap', () async {
    reachable = false;
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    final f = flusher();

    final delays = <Duration>[];
    for (var i = 0; i < 6; i++) {
      await f.pollOnce();
      delays.add(f.delayFor(bob)!);
      clock.current = clock.current.add(f.delayFor(bob)!);
    }

    expect(
        delays.map((d) => d.inSeconds).toList(), [15, 30, 60, 120, 120, 120]);
    expect(sent, isEmpty);
    expect(outbox.entries.single.state, OutboxState.queued);
  });

  test('a contact is not checked again before its delay', () async {
    reachable = false;
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    final f = flusher();

    await f.pollOnce();
    await f.pollOnce();
    expect(presenceChecks, 1);
  });

  test('a contact that comes back resets the backoff', () async {
    reachable = false;
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    final f = flusher();
    for (var i = 0; i < 3; i++) {
      await f.pollOnce();
      clock.current = clock.current.add(f.delayFor(bob)!);
    }

    reachable = true;
    await f.pollOnce();
    expect(f.delayFor(bob), isNull);
    expect(sent, hasLength(1));
  });

  test('a failed send puts the messages back in the queue', () async {
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    final f = flusher(
      send: (_, __) async => throw const ProtocolException('closed'),
    );

    await f.pollOnce();
    expect(outbox.entries.single.state, OutboxState.queued);
    expect(outbox.entries.single.attempts, 1);
  });

  test('a sent message is not sent again before its ack can arrive', () async {
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    final f = flusher();

    await f.pollOnce();
    clock.current = clock.current.add(const Duration(seconds: 10));
    await f.pollOnce();
    expect(sent, hasLength(1));
  });

  test('an unacked message is sent again on a later poll', () async {
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    final f = flusher();

    await f.pollOnce();
    clock.current = clock.current.add(const Duration(seconds: 31));
    await f.pollOnce();
    expect(sent, hasLength(2));
    expect(outbox.entries.single.attempts, 2);
  });

  test('an acked message is never sent again', () async {
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    final f = flusher();

    await f.pollOnce();
    await outbox.markDelivered(msgId(1));
    clock.current = clock.current.add(const Duration(minutes: 5));
    expect(await f.pollOnce(), isNull);
    expect(sent, hasLength(1));
  });

  test('an ack that arrives during the send is kept', () async {
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    final f = flusher(
      send: (_, entries) async {
        await outbox.markDelivered(msgId(1));
      },
    );

    await f.pollOnce();
    expect(outbox.isEmpty, isTrue);
  });

  test('a presence check that throws counts as unreachable', () async {
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    final f = OutboxFlusher(
      outbox: outbox,
      isReachable: (_) async => throw const ProtocolException('down'),
      send: (_, __) async => sent.add([]),
      sleep: clock.sleep,
      now: clock.now,
    );

    await f.pollOnce();
    expect(sent, isEmpty);
    expect(f.delayFor(bob), const Duration(seconds: 15));
  });

  test('contacts are flushed independently', () async {
    await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
    await outbox.enqueue(contactId: carol, msgId: msgId(2), payload: [2]);
    final f = OutboxFlusher(
      outbox: outbox,
      isReachable: (contactId) async => contactId == carol,
      send: (contactId, entries) async => sent.add([contactId]),
      sleep: clock.sleep,
      now: clock.now,
    );

    await f.pollOnce();
    expect(sent, [
      [carol],
    ]);
    expect(f.delayFor(bob), const Duration(seconds: 15));
  });

  group('polling stops', () {
    test('an empty queue never polls', () async {
      final f = flusher();
      f.wake();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(f.isRunning, isFalse);
      expect(presenceChecks, 0);
    });

    test('the loop stops and reports idle once the queue is empty', () async {
      await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
      final f = flusher(
        send: (_, entries) async {
          sent.add([]);
          await outbox.markDelivered(msgId(1));
        },
      );

      f.wake();
      await eventually(() => idleCalls == 1);
      expect(f.isRunning, isFalse);
      expect(sent, hasLength(1));
    });

    test('pausing for the background stops polling', () async {
      reachable = false;
      await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
      final f = flusher();

      f.wake();
      await eventually(() => presenceChecks >= 2);
      f.pause();
      await eventually(() => !f.isRunning);
      final checks = presenceChecks;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(presenceChecks, checks);
      expect(idleCalls, 1);
    });

    test('a paused flusher does not start on a new message', () async {
      final f = flusher()..pause();
      await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
      f.wake();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(presenceChecks, 0);

      f.resume();
      await eventually(() => sent.isNotEmpty);
      f.pause();
    });

    test('a new message wakes a sleeping loop', () async {
      reachable = false;
      await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
      final slowSleeps = Completer<void>();
      final f = OutboxFlusher(
        outbox: outbox,
        isReachable: (contactId) async => contactId == carol,
        send: (contactId, entries) async => sent.add([contactId]),
        sleep: (_) => slowSleeps.future,
        now: clock.now,
      );

      f.wake();
      await eventually(() => f.isRunning);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await outbox.enqueue(contactId: carol, msgId: msgId(2), payload: [2]);
      f.wake();

      await eventually(() => sent.isNotEmpty);
      expect(sent.single, [carol]);
      f.pause();
    });
  });
}
