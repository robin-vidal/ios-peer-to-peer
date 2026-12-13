import 'dart:convert';
import 'dart:typed_data';

import 'package:p2pchat/data/sqlite_database.dart';
import 'package:p2pchat/secure_enclave_signing.dart';
import 'package:p2pchat/utils.dart';
import 'package:registry_client/registry_client.dart';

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
    final conversationId = row['conversationId'] as String;
    final ciphertext = row['message'] as String;

    final intMessage = aesGcmOpen(
      key: key,
      nonce: Uint8List(gcmNonceLength),
      associatedData: stringToIntList(conversationId),
      ciphertext: stringToIntList(ciphertext),
    );

    final message = utf8.decode(intMessage);

    return ChatMessageModel._(
      id: Uint8List.fromList((row["id"] as String).codeUnits),
      conversationId: Uint8List.fromList(
        (row["conversationId"] as String).codeUnits,
      ),
      message: message,
      byUser: row['byUser'] as bool,
      ack: row['ack'] as bool,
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
      whereArgs: [conversationId],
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
      whereArgs: [msgId, conversationId],
    )).firstOrNull;

    if (row != null) {
      return _rowToInstance(key, row);
    }

    return null;
  }

  static Future<void> addMessages(
    Uint8List conversationId,
    String message,
    bool byUser,
    DateTime timestamp,
  ) async {
    final key = await _signing.getOrCreateStorageKey();
    final database = await _db.getDb();

    final encryptedMessage = aesGcmSeal(
      key: key,
      nonce: Uint8List(gcmNonceLength),
      associatedData: conversationId,
      plaintext: stringToIntList(message),
    );

    database.insert("ChatMessage", {
      "conversationId": conversationId,
      "message": encryptedMessage.toString(),
      "byUser": byUser,
      "ack": !byUser,
      "timestamp": timestamp.millisecondsSinceEpoch,
    });
  }

  static Future<void> ackMessage(
    Uint8List conversationId,
    Uint8List messageId,
  ) async {
    final database = await _db.getDb();

    database.update(
      "ChatMessage",
      {'ack': true},
      where: "id = ? AND conversationId = ?",
      whereArgs: [
        String.fromCharCodes(messageId),
        String.fromCharCodes(conversationId),
      ],
    );
  }

  static Future<void> deleteConversation(Uint8List conversationId) async {
    final database = await _db.getDb();
    database.delete(
      "ChatMessage",
      where: "conversationId = ?",
      whereArgs: [String.fromCharCodes(conversationId)],
    );
  }
}
