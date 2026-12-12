import 'dart:typed_data';

import 'package:p2pchat/data/sqlite_database.dart';
import 'package:p2pchat/secure_enclave_signing.dart';
import 'package:p2pchat/utils.dart';
import 'package:registry_client/registry_client.dart';

class ChatMessageModel {
  final int id;
  final String conversationId;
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

  static Future<List<ChatMessageModel>> getMessages(
    String conversationId,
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
      final conversationId = row['conversationId'] as String;
      final ciphertext = row['message'] as String;

      final intMessage = aesGcmOpen(
        key: key,
        nonce: Uint8List(gcmNonceLength),
        associatedData: stringToIntList(conversationId),
        ciphertext: stringToIntList(ciphertext),
      );

      final message = intMessage.toString();

      result.add(
        ChatMessageModel._(
          id: row["id"] as int,
          conversationId: conversationId,
          message: message,
          byUser: row['byUser'] as bool,
          ack: row['ack'] as bool,
          timestamp: row['timestamp'] as int,
        ),
      );
    }

    return result;
  }

  static Future<void> addMessages(
    String conversationId,
    String message,
    bool byUser,
    DateTime timestamp,
  ) async {
    final key = await _signing.getOrCreateStorageKey();
    final database = await _db.getDb();

    final encryptedMessage = aesGcmSeal(
      key: key,
      nonce: Uint8List(gcmNonceLength),
      associatedData: stringToIntList(conversationId),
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

  static Future<void> ackMessage(String conversationId, int messageId) async {
    final database = await _db.getDb();

    database.update(
      "ChatMessage",
      {'ack': true},
      where: "id = ? AND conversationId = ?",
      whereArgs: [messageId, conversationId],
    );
  }

  static Future<void> deleteConversation(String conversationId) async {
    final database = await _db.getDb();
    database.delete(
      "ChatMessage",
      where: "conversationId = ?",
      whereArgs: [conversationId],
    );
  }
}
