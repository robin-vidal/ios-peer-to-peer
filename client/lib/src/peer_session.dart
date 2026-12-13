import 'dart:async';
import 'dart:typed_data';

import 'crypto.dart';
import 'exceptions.dart';
import 'frame.dart';
import 'peer_tls.dart';
import 'session_handshake.dart';

const Duration keepaliveInterval = Duration(seconds: 20);
const Duration peerSilenceTimeout = Duration(seconds: 60);
const Duration handshakeTimeout = Duration(seconds: 5);

enum PeerRole { dialer, listener }

typedef ListenerHandshake = Future<(String, SessionKeys)> Function(
  FrameConnection connection,
  bool Function(String contactId) admit,
);

typedef DialerHandshake = Future<SessionKeys> Function(
  FrameConnection connection,
  String contactId,
);

class SessionTable {
  final Map<String, PeerSession?> _entries = {};

  PeerSession? operator [](String contactId) => _entries[contactId];

  bool isTaken(String contactId) => _entries.containsKey(contactId);

  int get length => _entries.length;

  bool reserve(String contactId) {
    if (_entries.containsKey(contactId)) {
      return false;
    }
    _entries[contactId] = null;
    return true;
  }

  void attach(PeerSession session) {
    if (!_entries.containsKey(session.contactId) ||
        _entries[session.contactId] != null) {
      throw StateError('${session.contactId} was not reserved');
    }
    _entries[session.contactId] = session;
  }

  void cancelReservation(String contactId) {
    if (_entries.containsKey(contactId) && _entries[contactId] == null) {
      _entries.remove(contactId);
    }
  }

  void _remove(PeerSession session) {
    if (identical(_entries[session.contactId], session)) {
      _entries.remove(session.contactId);
    }
  }
}

class PeerSession {
  PeerSession._({
    required this.contactId,
    required this.role,
    required this.keys,
    required FrameConnection connection,
    required SessionTable table,
    required Duration keepaliveEvery,
    required Duration silenceTimeout,
  })  : _connection = connection,
        _table = table,
        _keepaliveEvery = keepaliveEvery,
        _silenceTimeout = silenceTimeout;

  static PeerSession open({
    required String contactId,
    required PeerRole role,
    required SessionKeys keys,
    required FrameConnection connection,
    required SessionTable table,
    Duration keepaliveEvery = keepaliveInterval,
    Duration silenceTimeout = peerSilenceTimeout,
  }) {
    final session = PeerSession._(
      contactId: contactId,
      role: role,
      keys: keys,
      connection: connection,
      table: table,
      keepaliveEvery: keepaliveEvery,
      silenceTimeout: silenceTimeout,
    );
    table.attach(session);
    session._start();
    return session;
  }

  final String contactId;
  final PeerRole role;

  /// The keys the handshake derived, wiped when the session closes.
  final SessionKeys keys;

  final FrameConnection _connection;
  final SessionTable _table;
  final Duration _keepaliveEvery;
  final Duration _silenceTimeout;

  final StreamController<Frame> _frames = StreamController<Frame>();
  final Completer<void> _done = Completer<void>();
  Future<void> _writes = Future<void>.value();
  Timer? _keepaliveTimer;
  Timer? _silenceTimer;
  bool _closed = false;
  int _sendCounter = 0;
  int _receiveCounter = 0;

  Stream<Frame> get frames => _frames.stream;

  Future<void> get done => _done.future;

  bool get isClosed => _closed;

  Future<void> send(FrameType type, List<int> payload) {
    if (type != FrameType.message && type != FrameType.ack) {
      throw ArgumentError.value(type, 'type', 'only message and ack');
    }
    final sealed = aesGcmSeal(
      key: keys.sendKey,
      nonce: _sealNonce(_sendCounter++),
      associatedData: frameHeader(type, payload.length + gcmTagLength),
      plaintext: payload,
    );
    return _write(type, sealed);
  }

  Uint8List _sealNonce(int counter) {
    final nonce = Uint8List(gcmNonceLength);
    ByteData.view(nonce.buffer).setUint64(4, counter);
    return nonce;
  }

  Future<void> close() async {
    if (_closed) {
      return _done.future;
    }
    _closed = true;
    _keepaliveTimer?.cancel();
    _silenceTimer?.cancel();
    _table._remove(this);
    keys.wipe();
    await _connection.close().onError((_, __) {});
    unawaited(_frames.close());
    _done.complete();
  }

  void _start() {
    _armKeepalive();
    _armSilence();
    unawaited(_readLoop());
  }

  Future<void> _write(FrameType type, List<int> payload) {
    if (_closed) {
      return Future<void>.error(
        const ProtocolException('the session is closed'),
      );
    }
    final write = _writes.then((_) async {
      if (_closed) {
        throw const ProtocolException('the session is closed');
      }
      await _connection.send(type, payload);
      _armKeepalive();
    });
    _writes = write.then((_) {}, onError: (Object _) => close());
    return write;
  }

  Future<void> _readLoop() async {
    await _readFrames().then((_) {}, onError: (Object _) {});
    await close();
  }

  Future<void> _readFrames() async {
    while (!_closed) {
      final frame = await _connection.next();
      if (frame == null) {
        return;
      }
      _armSilence();
      switch (frame.type) {
        case FrameType.keepalive:
          break;
        case FrameType.handshake:
          throw const ProtocolException(
            'a handshake frame after the session is established',
          );
        case FrameType.message:
        case FrameType.ack:
          final opened = aesGcmOpen(
            key: keys.receiveKey,
            nonce: _sealNonce(_receiveCounter++),
            associatedData: frame.header,
            ciphertext: frame.payload,
          );
          _frames.add(Frame(frame.type, opened, header: frame.header));
      }
    }
  }

  void _armKeepalive() {
    _keepaliveTimer?.cancel();
    if (_closed) {
      return;
    }
    _keepaliveTimer = Timer(_keepaliveEvery, () {
      _write(FrameType.keepalive, const <int>[]).ignore();
    });
  }

  void _armSilence() {
    _silenceTimer?.cancel();
    if (_closed) {
      return;
    }
    _silenceTimer = Timer(_silenceTimeout, close);
  }
}
