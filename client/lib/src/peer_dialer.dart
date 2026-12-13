import 'dart:async';
import 'dart:math';

import 'exceptions.dart';
import 'peer_address.dart';
import 'peer_session.dart';
import 'peer_tls.dart';
import 'session_handshake.dart';

class ReconnectPolicy {
  const ReconnectPolicy({
    this.initialDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 16),
    this.jitter = 0.2,
    this.giveUpAfter = const Duration(minutes: 2),
  });

  final Duration initialDelay;
  final Duration maxDelay;
  final double jitter;
  final Duration giveUpAfter;

  Duration delayFor(int attempt, Random random) {
    final exponent = min(attempt, 30);
    final base = min(
      initialDelay.inMicroseconds * pow(2, exponent),
      maxDelay.inMicroseconds.toDouble(),
    );
    final spread = 1 + jitter * (random.nextDouble() * 2 - 1);
    return Duration(microseconds: (base * spread).round());
  }
}

typedef AddressLookup = Future<PeerAddress?> Function(String contactId);

class PeerDialer {
  PeerDialer({
    required SessionTable sessions,
    required DialerHandshake handshake,
    required AddressLookup lookup,
    ReconnectPolicy policy = const ReconnectPolicy(),
    Duration connectTimeout = const Duration(seconds: 10),
    Duration timeout = handshakeTimeout,
    Future<void> Function(Duration delay)? sleep,
    DateTime Function()? now,
    Random? random,
  })  : _sessions = sessions,
        _handshake = handshake,
        _lookup = lookup,
        _policy = policy,
        _connectTimeout = connectTimeout,
        _handshakeTimeout = timeout,
        _sleep = sleep ?? ((delay) => Future<void>.delayed(delay)),
        _now = now ?? DateTime.now,
        _random = random ?? Random.secure();

  final SessionTable _sessions;
  final DialerHandshake _handshake;
  final AddressLookup _lookup;
  final ReconnectPolicy _policy;
  final Duration _connectTimeout;
  final Duration _handshakeTimeout;
  final Future<void> Function(Duration delay) _sleep;
  final DateTime Function() _now;
  final Random _random;
  final Map<String, Future<PeerSession>> _inFlight = {};

  Future<PeerSession> connect(String contactId) {
    final running = _inFlight[contactId];
    if (running != null) {
      return running;
    }
    // ignore: discarded_futures
    final attempt = _connectWithRetry(contactId).whenComplete(() {
      _inFlight.remove(contactId); // ignore: discarded_futures
    });
    _inFlight[contactId] = attempt;
    return attempt;
  }

  Future<PeerSession> _connectWithRetry(String contactId) async {
    final started = _now();
    Object? lastFailure;
    for (var attempt = 0;; attempt++) {
      final open = _sessions[contactId];
      if (open != null && !open.isClosed) {
        return open;
      }

      try {
        final session = await _dialOnce(contactId);
        if (session != null) {
          return session;
        }
        lastFailure = 'no published address';
      } on Exception catch (failure) {
        lastFailure = failure;
      }

      final delay = _policy.delayFor(attempt, _random);
      if (_now().difference(started) + delay > _policy.giveUpAfter) {
        throw PeerUnreachableException(
          'gave up on $contactId after ${attempt + 1} attempts: $lastFailure',
        );
      }
      await _sleep(delay);
    }
  }

  Future<PeerSession?> _dialOnce(String contactId) async {
    final address = await _lookup(contactId);
    if (address == null) {
      return null;
    }
    address.validate();

    if (!_sessions.reserve(contactId)) {
      throw const _SessionBusy();
    }

    FrameConnection? connection;
    SessionKeys? keys;
    try {
      final socket = await dialPeer(
        host: address.host,
        port: address.port,
        timeout: _connectTimeout,
      );
      connection = FrameConnection(socket);
      keys = await _handshake(connection, contactId).timeout(_handshakeTimeout);
      return PeerSession.open(
        contactId: contactId,
        role: PeerRole.dialer,
        keys: keys,
        connection: connection,
        table: _sessions,
      );
    } on Object {
      keys?.wipe();
      _sessions.cancelReservation(contactId);
      await connection?.close().onError((_, __) {});
      rethrow;
    }
  }
}

class _SessionBusy implements Exception {
  const _SessionBusy();

  @override
  String toString() => 'a session with this contact is being opened';
}
