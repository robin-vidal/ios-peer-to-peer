import 'dart:convert';
import 'dart:typed_data';

import 'package:p2pchat/data/sqlite_database.dart';
import 'package:p2pchat/secure_enclave_signing.dart';
import 'package:registry_client/registry_client.dart';
import 'package:sqflite/sqflite.dart';

class ChatMessageModel {
  final Uint8List id;
  final Uint8List conversationId;
  final String message;
  final bool byUser;
  final bool ack;
  final int timestamp;

  static final SqliteDatabase _db = SqliteDatabase();
  static final SecureEnclaveSigning _signing = SecureEnclaveSigning();

  ChatMessageModel._({
    required this.id,
    required this.conversationId,
    required this.message,
    required this.byUser,
    required this.ack,
    required this.timestamp,
  });

  static ChatMessageModel _rowToInstance(
    Uint8List key,
    Map<String, Object?> row,
  ) {
    final conversationId = base64.decode(row['conversationId'] as String);
    final codec = EncryptedBlobCodec(key: key, context: conversationId);
    final message = codec.open(row['message'] as String);

    return ChatMessageModel._(
      id: base64.decode(row['id'] as String),
      conversationId: conversationId,
      message: message,
      byUser: (row['byUser'] as int) != 0,
      ack: (row['ack'] as int) != 0,
      timestamp: row['timestamp'] as int,
    );
  }

  static Future<List<ChatMessageModel>> getMessages(
    Uint8List conversationId,
  ) async {
    final key = await _signing.getOrCreateStorageKey();
    final database = await _db.getDb();

    final result = <ChatMessageModel>[];

    final messageRows = await database.query(
      "ChatMessage",
      where: "conversationId = ?",
      whereArgs: [base64.encode(conversationId)],
      orderBy: "timestamp ASC",
    );

    for (var row in messageRows) {
      result.add(_rowToInstance(key, row));
    }

    return result;
  }

  static Future<ChatMessageModel?> getMessageById(
    Uint8List conversationId,
    Uint8List msgId,
  ) async {
    final key = await _signing.getOrCreateStorageKey();
    final database = await _db.getDb();

    final row = (await database.query(
      "ChatMessage",
      where: "id = ? AND conversationId = ?",
      whereArgs: [base64.encode(msgId), base64.encode(conversationId)],
    )).firstOrNull;

    if (row != null) {
      return _rowToInstance(key, row);
    }

    return null;
  }

  static Future<void> addMessages(
    Uint8List msgId,
    Uint8List conversationId,
    String message,
    bool byUser,
    DateTime timestamp,
  ) async {
    final key = await _signing.getOrCreateStorageKey();
    final database = await _db.getDb();

    final codec = EncryptedBlobCodec(key: key, context: conversationId);
    final envelope = codec.seal(message);

    await database.insert("ChatMessage", {
      "id": base64.encode(msgId),
      "conversationId": base64.encode(conversationId),
      "message": envelope,
      "byUser": byUser ? 1 : 0,
      "ack": byUser ? 0 : 1,
      "timestamp": timestamp.millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> ackMessage(
    Uint8List conversationId,
    Uint8List messageId,
  ) async {
    final database = await _db.getDb();

    await database.update(
      "ChatMessage",
      {'ack': 1},
      where: "id = ? AND conversationId = ?",
      whereArgs: [base64.encode(messageId), base64.encode(conversationId)],
    );
  }

  static Future<void> deleteConversation(Uint8List conversationId) async {
    final database = await _db.getDb();
    await database.delete(
      "ChatMessage",
      where: "conversationId = ?",
      whereArgs: [base64.encode(conversationId)],
    );
  }

  static Future<DateTime?> getLastMessageTime(Uint8List conversationId) async {
    final database = await _db.getDb();
    final fetchedRow = await database.query(
      "ChatMessage",
      where: "conversationId = ?",
      whereArgs: [base64.encode(conversationId)],
      orderBy: "timestamp DESC",
      limit: 1,
    );

    final row = fetchedRow.firstOrNull;
    if (row != null) {
      return DateTime.fromMillisecondsSinceEpoch(row['timestamp'] as int);
    }

    return null;
  }
}
