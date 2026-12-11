import 'dart:async';
import 'dart:math';

import 'outbox.dart';

class PollPolicy {
  const PollPolicy({
    this.interval = const Duration(seconds: 15),
    this.maxInterval = const Duration(minutes: 2),
    this.resendAfter = const Duration(seconds: 30),
  });

  final Duration interval;
  final Duration maxInterval;
  final Duration resendAfter;

  Duration backoff(Duration current) {
    final doubled = current * 2;
    return doubled > maxInterval ? maxInterval : doubled;
  }
}

typedef PresenceCheck = Future<bool> Function(String contactId);

typedef OutboxSender = Future<void> Function(
  String contactId,
  List<OutboxEntry> entries,
);

class OutboxFlusher {
  OutboxFlusher({
    required Outbox outbox,
    required PresenceCheck isReachable,
    required OutboxSender send,
    PollPolicy policy = const PollPolicy(),
    Future<void> Function()? onIdle,
    Future<void> Function(Duration delay)? sleep,
    DateTime Function()? now,
  })  : _outbox = outbox,
        _isReachable = isReachable,
        _send = send,
        _policy = policy,
        _onIdle = onIdle,
        _sleep = sleep ?? ((delay) => Future<void>.delayed(delay)),
        _now = now ?? DateTime.now;

  final Outbox _outbox;
  final PresenceCheck _isReachable;
  final OutboxSender _send;
  final PollPolicy _policy;
  final Future<void> Function()? _onIdle;
  final Future<void> Function(Duration delay) _sleep;
  final DateTime Function() _now;

  final Map<String, Duration> _delay = {};
  final Map<String, DateTime> _nextCheck = {};
  bool _paused = false;
  bool _running = false;
  Completer<void> _kick = Completer<void>();
  int _polls = 0;

  bool get isRunning => _running;

  bool get isPaused => _paused;

  int get polls => _polls;

  Duration? delayFor(String contactId) => _delay[contactId];

  void wake() {
    if (_running) {
      if (!_kick.isCompleted) {
        _kick.complete();
      }
      return;
    }
    if (_paused || !_hasWork()) {
      return;
    }
    _running = true;
    unawaited(_loop());
  }

  void pause() {
    _paused = true;
    if (!_kick.isCompleted) {
      _kick.complete();
    }
  }

  void resume() {
    _paused = false;
    wake();
  }

  void contactReachable(String contactId) {
    _delay.remove(contactId);
    _nextCheck.remove(contactId);
    wake();
  }

  Future<Duration?> pollOnce() async {
    final now = _now();
    for (final contactId in _outbox.contactsWaiting) {
      if (_paused) {
        return null;
      }
      final due = _nextCheck[contactId];
      if (due != null && due.isAfter(now)) {
        continue;
      }
      final toSend = _dueEntries(contactId, now);
      if (toSend.isEmpty) {
        _schedule(contactId, now, _policy.resendAfter);
        continue;
      }
      _polls++;
      final reachable = await _isReachable(contactId).then(
        (value) => value,
        onError: (Object _) => false,
      );
      if (!reachable) {
        final current = _delay[contactId];
        final next =
            current == null ? _policy.interval : _policy.backoff(current);
        _delay[contactId] = next;
        _schedule(contactId, now, next);
        continue;
      }
      _delay.remove(contactId);
      await _flush(contactId, toSend);
      _schedule(contactId, now, _policy.interval);
    }
    return _nextWake(now);
  }

  Future<void> _loop() async {
    try {
      while (!_paused && _hasWork()) {
        _kick = Completer<void>();
        final wait = await pollOnce();
        if (wait == null || _paused || !_hasWork()) {
          break;
        }
        await Future.any([_sleep(wait), _kick.future]);
      }
    } finally {
      _running = false;
      final onIdle = _onIdle;
      if (onIdle != null) {
        await onIdle().then((_) {}, onError: (Object _) {});
      }
    }
  }

  Future<void> _flush(String contactId, List<OutboxEntry> entries) async {
    for (final entry in entries) {
      await _outbox.markSending(entry);
    }
    try {
      await _send(contactId, entries);
    } on Object {
      for (final entry in entries) {
        if (_outbox.stateOf(entry.msgId) == OutboxState.sending) {
          await _outbox.markFailed(entry);
        }
      }
      _delay[contactId] = _policy.interval;
      return;
    }
    for (final entry in entries) {
      if (_outbox.stateOf(entry.msgId) == OutboxState.sending) {
        await _outbox.markSent(entry);
      }
    }
  }

  List<OutboxEntry> _dueEntries(String contactId, DateTime now) => [
        for (final entry in _outbox.pendingFor(contactId))
          if (entry.state == OutboxState.queued ||
              (entry.state == OutboxState.sent &&
                  now.difference(entry.lastSentAt ?? now) >=
                      _policy.resendAfter))
            entry,
      ];

  void _schedule(String contactId, DateTime now, Duration delay) {
    _nextCheck[contactId] = now.add(delay);
  }

  Duration? _nextWake(DateTime now) {
    final waiting = _outbox.contactsWaiting;
    _nextCheck.removeWhere((contact, _) => !waiting.contains(contact));
    _delay.removeWhere((contact, _) => !waiting.contains(contact));
    if (waiting.isEmpty) {
      return null;
    }
    var soonest = _policy.maxInterval;
    for (final contactId in waiting) {
      final due = _nextCheck[contactId];
      final wait = due == null ? Duration.zero : due.difference(now);
      soonest = Duration(
        microseconds: min(soonest.inMicroseconds, max(0, wait.inMicroseconds)),
      );
    }
    return soonest;
  }

  bool _hasWork() => !_outbox.isEmpty;
}
