import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'chat_message.dart';
import 'codec.dart';
import 'contact_card.dart';
import 'encrypted_store.dart';
import 'exceptions.dart';
import 'identity.dart';

class LedgerState {
  LedgerState({
    required this.conversationId,
    this.nextSend = 1,
    this.nextExpected = 1,
    Set<String>? known,
    Set<String>? unacked,
  })  : known = known ?? <String>{},
        unacked = unacked ?? <String>{};

  final String conversationId;
  int nextSend;
  int nextExpected;
  final Set<String> known;
  final Set<String> unacked;

  Map<String, Object> toJson() => {
        'version': 1,
        'conversation': conversationId,
        'nextSend': nextSend,
        'nextExpected': nextExpected,
        'known': known.toList()..sort(),
        'unacked': unacked.toList()..sort(),
      };

  static LedgerState fromJson(Object? json, String conversationId) {
    if (json is! Map<String, dynamic> || json['version'] != 1) {
      throw const ProtocolException('unsupported ledger state');
    }
    final nextSend = json['nextSend'];
    final nextExpected = json['nextExpected'];
    if (json['conversation'] != conversationId ||
        nextSend is! int ||
        nextExpected is! int ||
        nextSend < 1 ||
        nextExpected < 1) {
      throw const ProtocolException('corrupt ledger state');
    }
    return LedgerState(
      conversationId: conversationId,
      nextSend: nextSend,
      nextExpected: nextExpected,
      known: _ids(json['known']),
      unacked: _ids(json['unacked']),
    );
  }

  static Set<String> _ids(Object? value) {
    if (value is! List<dynamic>) {
      throw const ProtocolException('corrupt ledger state');
    }
    final ids = <String>{};
    for (final id in value) {
      if (id is! String || id.length != idLength * 2) {
        throw const ProtocolException('corrupt ledger state');
      }
      hexDecode(id);
      ids.add(id);
    }
    return ids;
  }
}

abstract interface class LedgerStore {
  Future<LedgerState?> load(String conversationId);

  Future<void> save(LedgerState state);
}

class MemoryLedgerStore implements LedgerStore {
  final Map<String, String> _saved = {};

  @override
  Future<LedgerState?> load(String conversationId) async {
    final text = _saved[conversationId];
    return text == null
        ? null
        : LedgerState.fromJson(jsonDecode(text), conversationId);
  }

  @override
  Future<void> save(LedgerState state) async {
    _saved[state.conversationId] = jsonEncode(state.toJson());
  }
}

class FileLedgerStore implements LedgerStore {
  FileLedgerStore(this.directory);

  final Directory directory;

  File _file(String conversationId) =>
      File('${directory.path}/$conversationId.json');

  @override
  Future<LedgerState?> load(String conversationId) async {
    final file = _file(conversationId);
    if (!await file.exists()) {
      return null;
    }
    final Object? json;
    try {
      json = jsonDecode(await file.readAsString());
    } on FormatException {
      throw const ProtocolException('corrupt ledger state');
    }
    return LedgerState.fromJson(json, conversationId);
  }

  @override
  Future<void> save(LedgerState state) async {
    await directory.create(recursive: true);
    final file = _file(state.conversationId);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(state.toJson()), flush: true);
    await temporary.rename(file.path);
  }
}

/// Encrypts each conversation's ledger file at rest with a caller-supplied
/// AES-256 key.
///
/// The key's storage (Keychain, `ThisDeviceOnly`) and the file's backup
/// exclusion are the caller's responsibility; this class only ensures the
/// bytes written to disk are never the plaintext JSON. Each conversation's
/// ciphertext is bound to its own `conversationId`, so a file cannot be
/// substituted for another conversation's.
class EncryptedFileLedgerStore implements LedgerStore {
  EncryptedFileLedgerStore(this.directory, {required this.key});

  final Directory directory;
  final Uint8List key;

  File _file(String conversationId) =>
      File('${directory.path}/$conversationId.json');

  EncryptedBlobCodec _codecFor(String conversationId) => EncryptedBlobCodec(
        key: key,
        context: utf8.encode(conversationId),
      );

  @override
  Future<LedgerState?> load(String conversationId) async {
    final file = _file(conversationId);
    if (!await file.exists()) {
      return null;
    }
    final opened = _codecFor(conversationId).open(await file.readAsString());
    final Object? json;
    try {
      json = jsonDecode(opened);
    } on FormatException {
      throw const ProtocolException('corrupt ledger state');
    }
    return LedgerState.fromJson(json, conversationId);
  }

  @override
  Future<void> save(LedgerState state) async {
    await directory.create(recursive: true);
    final file = _file(state.conversationId);
    final temporary = File('${file.path}.tmp');
    final sealed = _codecFor(
      state.conversationId,
    ).seal(jsonEncode(state.toJson()));
    await temporary.writeAsString(sealed, flush: true);
    await temporary.rename(file.path);
  }
}

const int maxHeldMessages = 256;

enum ReceiveOutcome { delivered, duplicate, held, dropped, counterReset }

class ReceiveResult {
  const ReceiveResult(this.outcome, this.delivered);

  final ReceiveOutcome outcome;
  final List<ChatMessage> delivered;
}

class ConversationLedger {
  ConversationLedger._(this._self, this._contact, this._store, this._state);

  static Future<ConversationLedger> open({
    required Identity self,
    required ContactCard contact,
    required LedgerStore store,
  }) async {
    final conversationId = hexEncode(conversationIdOf(self.id, contact.id));
    final state = await store.load(conversationId) ??
        LedgerState(conversationId: conversationId);
    return ConversationLedger._(self, contact, store, state);
  }

  final Identity _self;
  final ContactCard _contact;
  final LedgerStore _store;
  final LedgerState _state;
  final Map<int, ChatMessage> _held = {};
  ChatMessage? _pendingReset;
  Future<void> _saving = Future<void>.value();

  String get conversationId => _state.conversationId;

  int get nextSendSeq => _state.nextSend;

  int get nextExpectedSeq => _state.nextExpected;

  bool get isIncomplete => _held.isNotEmpty;

  int? get missingFrom => _held.isEmpty ? null : _state.nextExpected;

  ChatMessage? get pendingReset => _pendingReset;

  Set<String> get unacked => Set.unmodifiable(_state.unacked);

  Future<OutgoingMessage> compose(List<int> body, {DateTime? now}) async {
    if (body.length > maxMessageBody) {
      throw ProtocolException(
        'a message body is at most $maxMessageBody bytes, got ${body.length}',
      );
    }
    final seq = _state.nextSend;
    _state.nextSend = seq + 1;
    await _save();

    final message = await composeMessage(
      author: _self,
      recipient: _contact,
      seq: seq,
      body: body,
      now: now,
    );
    _state.unacked.add(hexEncode(message.msgId));
    await _save();
    return message;
  }

  Future<ReceiveResult> receive(Uint8List payload) async {
    final message = openMessage(
      recipient: _self,
      author: _contact,
      payload: payload,
    );

    if (_state.known.contains(message.msgIdHex)) {
      return const ReceiveResult(ReceiveOutcome.duplicate, []);
    }

    if (message.seq > _state.nextExpected) {
      final held = _held[message.seq];
      if (held != null && held.msgIdHex == message.msgIdHex) {
        return const ReceiveResult(ReceiveOutcome.duplicate, []);
      }
      if (_held.length >= maxHeldMessages) {
        return const ReceiveResult(ReceiveOutcome.dropped, []);
      }
      _held[message.seq] = message;
      return const ReceiveResult(ReceiveOutcome.held, []);
    }

    if (message.seq < _state.nextExpected) {
      _pendingReset = message;
      return const ReceiveResult(ReceiveOutcome.counterReset, []);
    }

    final delivered = _deliverFrom(message);
    await _save();
    return ReceiveResult(ReceiveOutcome.delivered, delivered);
  }

  Future<List<ChatMessage>> acceptCounterReset() async {
    final reset = _pendingReset;
    if (reset == null) {
      throw StateError('no counter reset is pending');
    }
    _pendingReset = null;
    _held.clear();
    _state.nextExpected = reset.seq;
    final delivered = _deliverFrom(reset);
    await _save();
    return delivered;
  }

  void rejectCounterReset() {
    _pendingReset = null;
  }

  Future<ChatAck> acknowledge(ChatMessage message, {DateTime? now}) {
    if (!_state.known.contains(message.msgIdHex)) {
      throw StateError('only a delivered message is acknowledged');
    }
    return composeAck(acker: _self, message: message, now: now);
  }

  Future<bool> receiveAck(Uint8List payload) async {
    final ack = openAck(author: _self, acker: _contact, payload: payload);
    final removed = _state.unacked.remove(hexEncode(ack.msgId));
    if (removed) {
      await _save();
    }
    return removed;
  }

  List<ChatMessage> _deliverFrom(ChatMessage first) {
    final delivered = <ChatMessage>[];
    var next = first;
    while (true) {
      delivered.add(next);
      _state.known.add(next.msgIdHex);
      _state.nextExpected = next.seq + 1;
      final following = _held.remove(_state.nextExpected);
      if (following == null) {
        return delivered;
      }
      next = following;
    }
  }

  Future<void> _save() {
    final save = _saving.then((_) => _store.save(_state));
    _saving = save.then((_) {}, onError: (Object _) {});
    return save;
  }
}
