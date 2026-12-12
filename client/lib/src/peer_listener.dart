import 'dart:async';
import 'dart:io';

import 'exceptions.dart';
import 'peer_session.dart';
import 'peer_tls.dart';
import 'session_handshake.dart';

const int maxPendingHandshakes = 16;

class PeerListener {
  PeerListener._(
    this._server,
    this._sessions,
    this._handshake,
    this._onSession,
    this._handshakeTimeout,
  );

  static Future<PeerListener> bind({
    required Object address,
    required int port,
    required SessionTable sessions,
    required ListenerHandshake handshake,
    required void Function(PeerSession session) onSession,
    PeerCertificate? certificate,
    Duration timeout = handshakeTimeout,
  }) async {
    final server = await listenForPeers(
      address: address,
      port: port,
      certificate: certificate,
    );
    final listener = PeerListener._(
      server,
      sessions,
      handshake,
      onSession,
      timeout,
    );
    listener._subscription = server.listen(
      listener._accept,
      onError: (Object _) {},
      cancelOnError: false,
    );
    return listener;
  }

  final SecureServerSocket _server;
  final SessionTable _sessions;
  final ListenerHandshake _handshake;
  final void Function(PeerSession session) _onSession;
  final Duration _handshakeTimeout;
  final Set<FrameConnection> _pending = {};
  late final StreamSubscription<SecureSocket> _subscription;
  bool _closed = false;

  int get port => _server.port;

  int get pendingHandshakes => _pending.length;

  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    await _subscription.cancel();
    await _server.close();
    await Future.wait([
      for (final connection in _pending.toList()) connection.close(),
    ]);
    _pending.clear();
  }

  void _accept(SecureSocket socket) {
    if (_closed || _pending.length >= maxPendingHandshakes) {
      socket.destroy();
      return;
    }
    unawaited(_authenticate(FrameConnection(socket)));
  }

  Future<void> _authenticate(FrameConnection connection) async {
    _pending.add(connection);
    String? admitted;

    bool admit(String contactId) {
      if (admitted != null || _closed) {
        return false;
      }
      if (!_sessions.reserve(contactId)) {
        return false;
      }
      admitted = contactId;
      return true;
    }

    final PeerSession session;
    SessionKeys? keys;
    try {
      final (contactId, derived) =
          await _handshake(connection, admit).timeout(_handshakeTimeout);
      keys = derived;
      if (_closed || admitted == null || contactId != admitted) {
        throw const ProtocolException(
          'the handshake did not admit the contact it named',
        );
      }
      session = PeerSession.open(
        contactId: contactId,
        role: PeerRole.listener,
        keys: derived,
        connection: connection,
        table: _sessions,
      );
    } on Object {
      keys?.wipe();
      final reserved = admitted;
      if (reserved != null) {
        _sessions.cancelReservation(reserved);
      }
      await connection.close().onError((_, __) {});
      return;
    } finally {
      _pending.remove(connection);
    }

    try {
      _onSession(session);
    } on Object {
      await session.close();
    }
  }
}
