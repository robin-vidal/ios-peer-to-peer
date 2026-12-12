import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'codec.dart';
import 'encrypted_store.dart';
import 'exceptions.dart';

const int maxOutboxEntries = 256;
const int _msgIdHexLength = 64;

enum OutboxState { queued, sending, sent, delivered }

class OutboxEntry {
  OutboxEntry({
    required this.msgId,
    required this.contactId,
    required this.payload,
    required this.queuedAt,
    this.state = OutboxState.queued,
    this.attempts = 0,
    this.lastSentAt,
  });

  final String msgId;
  final String contactId;
  final Uint8List payload;
  final DateTime queuedAt;
  OutboxState state;
  int attempts;
  DateTime? lastSentAt;

  OutboxEntry snapshot() => OutboxEntry(
        msgId: msgId,
        contactId: contactId,
        payload: payload,
        queuedAt: queuedAt,
        state: state,
        attempts: attempts,
        lastSentAt: lastSentAt,
      );

  Map<String, Object?> toJson() => {
        'msgId': msgId,
        'contactId': contactId,
        'payload': base64.encode(payload),
        'queuedAt': queuedAt.toUtc().millisecondsSinceEpoch,
        'state': state.name,
        'attempts': attempts,
        'lastSentAt': lastSentAt?.toUtc().millisecondsSinceEpoch,
      };

  static OutboxEntry fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      throw const ProtocolException('corrupt outbox entry');
    }
    final msgId = json['msgId'];
    final contactId = json['contactId'];
    final payload = json['payload'];
    final queuedAt = json['queuedAt'];
    final state = json['state'];
    final attempts = json['attempts'];
    final lastSentAt = json['lastSentAt'];
    if (msgId is! String ||
        msgId.length != _msgIdHexLength ||
        contactId is! String ||
        contactId.length != _msgIdHexLength ||
        payload is! String ||
        queuedAt is! int ||
        state is! String ||
        attempts is! int ||
        attempts < 0 ||
        (lastSentAt != null && lastSentAt is! int)) {
      throw const ProtocolException('corrupt outbox entry');
    }
    hexDecode(msgId);
    hexDecode(contactId);
    final parsedState = OutboxState.values.where((s) => s.name == state);
    if (parsedState.isEmpty) {
      throw const ProtocolException('corrupt outbox entry');
    }
    return OutboxEntry(
      msgId: msgId,
      contactId: contactId,
      payload: decodeBase64Field(payload, name: 'outbox payload'),
      queuedAt: DateTime.fromMillisecondsSinceEpoch(queuedAt, isUtc: true),
      state: parsedState.single,
      attempts: attempts,
      lastSentAt: lastSentAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastSentAt as int, isUtc: true),
    );
  }
}

abstract interface class OutboxStore {
  Future<List<OutboxEntry>> load();

  Future<void> save(List<OutboxEntry> entries);
}

class MemoryOutboxStore implements OutboxStore {
  String? _saved;

  @override
  Future<List<OutboxEntry>> load() async {
    final saved = _saved;
    return saved == null ? [] : _decode(saved);
  }

  @override
  Future<void> save(List<OutboxEntry> entries) async {
    _saved = _encode(entries);
  }
}

class FileOutboxStore implements OutboxStore {
  FileOutboxStore(this.file);

  final File file;

  @override
  Future<List<OutboxEntry>> load() async {
    if (!await file.exists()) {
      return [];
    }
    return _decode(await file.readAsString());
  }

  @override
  Future<void> save(List<OutboxEntry> entries) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(_encode(entries), flush: true);
    await temporary.rename(file.path);
  }
}

/// Encrypts the outbox file at rest with a caller-supplied AES-256 key.
///
/// The key's storage (Keychain, `ThisDeviceOnly`) and the file's backup
/// exclusion are the caller's responsibility; this class only ensures the
/// bytes written to [file] are never the plaintext JSON.
class EncryptedFileOutboxStore implements OutboxStore {
  EncryptedFileOutboxStore({required this.file, required Uint8List key})
      : _codec = EncryptedBlobCodec(key: key, context: utf8.encode('outbox'));

  final File file;
  final EncryptedBlobCodec _codec;

  @override
  Future<List<OutboxEntry>> load() async {
    if (!await file.exists()) {
      return [];
    }
    return _decode(_codec.open(await file.readAsString()));
  }

  @override
  Future<void> save(List<OutboxEntry> entries) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      _codec.seal(_encode(entries)),
      flush: true,
    );
    await temporary.rename(file.path);
  }
}

String _encode(List<OutboxEntry> entries) => jsonEncode({
      'version': 1,
      'entries': [for (final entry in entries) entry.toJson()],
    });

List<OutboxEntry> _decode(String text) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw const ProtocolException('corrupt outbox');
  }
  if (json is! Map<String, dynamic> || json['version'] != 1) {
    throw const ProtocolException('unsupported outbox');
  }
  final entries = json['entries'];
  if (entries is! List<dynamic>) {
    throw const ProtocolException('corrupt outbox');
  }
  return [for (final entry in entries) OutboxEntry.fromJson(entry)];
}

class Outbox {
  Outbox._(this._store, this._entries, this._now);

  static Future<Outbox> open({
    required OutboxStore store,
    DateTime Function()? now,
  }) async {
    final entries = await store.load();
    for (final entry in entries) {
      if (entry.state == OutboxState.sending) {
        entry.state = OutboxState.queued;
      }
    }
    entries.removeWhere((entry) => entry.state == OutboxState.delivered);
    return Outbox._(store, entries, now ?? DateTime.now);
  }

  final OutboxStore _store;
  final List<OutboxEntry> _entries;
  final DateTime Function() _now;
  final StreamController<OutboxEntry> _changes =
      StreamController<OutboxEntry>.broadcast();
  Future<void> _saving = Future<void>.value();

  Stream<OutboxEntry> get changes => _changes.stream;

  List<OutboxEntry> get entries => List.unmodifiable(_entries);

  bool get isEmpty => _entries.isEmpty;

  int get length => _entries.length;

  Set<String> get contactsWaiting => {
        for (final entry in _entries) entry.contactId,
      };

  OutboxState? stateOf(String msgId) {
    for (final entry in _entries) {
      if (entry.msgId == msgId) {
        return entry.state;
      }
    }
    return null;
  }

  List<OutboxEntry> pendingFor(String contactId) => [
        for (final entry in _entries)
          if (entry.contactId == contactId) entry,
      ];

  Future<OutboxEntry> enqueue({
    required String contactId,
    required List<int> msgId,
    required List<int> payload,
  }) async {
    final id = hexEncode(msgId);
    if (id.length != _msgIdHexLength) {
      throw const ProtocolException('a message id must be 32 bytes');
    }
    hexDecode(contactId);
    if (contactId.length != _msgIdHexLength) {
      throw const ProtocolException('a contact id must be 32 bytes');
    }
    for (final entry in _entries) {
      if (entry.msgId == id) {
        return entry;
      }
    }
    if (_entries.length >= maxOutboxEntries) {
      throw const OutboxFullException(
        'the outbox holds $maxOutboxEntries messages already',
      );
    }
    final entry = OutboxEntry(
      msgId: id,
      contactId: contactId,
      payload: Uint8List.fromList(payload),
      queuedAt: _now().toUtc(),
    );
    _entries.add(entry);
    await _commit(entry);
    return entry;
  }

  Future<void> markSending(OutboxEntry entry) async {
    _require(entry);
    entry.state = OutboxState.sending;
    entry.attempts++;
    await _commit(entry);
  }

  Future<void> markSent(OutboxEntry entry) async {
    _require(entry);
    entry.state = OutboxState.sent;
    entry.lastSentAt = _now().toUtc();
    await _commit(entry);
  }

  Future<void> markFailed(OutboxEntry entry) async {
    _require(entry);
    entry.state = OutboxState.queued;
    await _commit(entry);
  }

  Future<bool> markDelivered(List<int> msgId) async {
    final id = hexEncode(msgId);
    for (final entry in _entries) {
      if (entry.msgId == id) {
        entry.state = OutboxState.delivered;
        _entries.remove(entry);
        await _commit(entry);
        return true;
      }
    }
    return false;
  }

  Future<void> close() => _changes.close();

  void _require(OutboxEntry entry) {
    if (!_entries.contains(entry)) {
      throw StateError('the entry is not in the outbox');
    }
  }

  Future<void> _commit(OutboxEntry entry) {
    final snapshot = List<OutboxEntry>.of(_entries);
    final save = _saving.then((_) => _store.save(snapshot));
    _saving = save.then((_) {}, onError: (Object _) {});
    if (!_changes.isClosed) {
      _changes.add(entry.snapshot());
    }
    return save;
  }
}
