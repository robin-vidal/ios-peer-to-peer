import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' show ECPrivateKey;

import 'codec.dart';
import 'contact_card.dart';
import 'crypto.dart';
import 'exceptions.dart';
import 'identity.dart';

const String messageDomain = 'ios-chat-msg-v1';
const String ackDomain = 'ios-chat-ack-v1';
const String conversationDomain = 'ios-chat-conv-v1';
const String messageKeyDomain = 'ios-chat-key-v1';

const int maxMessageBody = 64512;
const int idLength = 32;
const int wrappedKeyLength = publicKeyLength + aesKeyLength + gcmTagLength;
const int keysEntryLength = idLength + wrappedKeyLength;

const int _maxMillisecondsSinceEpoch = 8640000000000000;

Uint8List rawId(String hexId) {
  final bytes = hexDecode(hexId);
  if (bytes.length != idLength) {
    throw const ProtocolException('an id must be 32 bytes');
  }
  return bytes;
}

Uint8List conversationIdOf(String idA, String idB) {
  final a = rawId(idA);
  final b = rawId(idB);
  final order = _compare(a, b);
  if (order == 0) {
    throw const ProtocolException('a conversation needs two identities');
  }
  final low = order < 0 ? a : b;
  final high = order < 0 ? b : a;
  return sha256Of(
    (FieldWriter()
          ..raw(utf8.encode(conversationDomain))
          ..field(low)
          ..field(high))
        .take(),
  );
}

class OutgoingMessage {
  OutgoingMessage._({
    required this.conversationId,
    required this.seq,
    required this.timestamp,
    required this.signed,
    required this.signature,
  }) : msgId = sha256Of(signed);

  final Uint8List conversationId;
  final int seq;
  final DateTime timestamp;
  final Uint8List signed;
  final Uint8List signature;
  final Uint8List msgId;

  Uint8List get payload => (FieldWriter()
        ..field(signed)
        ..field(signature))
      .take();
}

class ChatMessage {
  ChatMessage._({
    required this.conversationId,
    required this.authorId,
    required this.seq,
    required this.timestamp,
    required this.body,
    required this.signed,
  }) : msgId = sha256Of(signed);

  final Uint8List conversationId;
  final Uint8List authorId;
  final int seq;
  final DateTime timestamp;
  final Uint8List body;
  final Uint8List signed;
  final Uint8List msgId;

  String get text => utf8.decode(body, allowMalformed: true);

  String get msgIdHex => hexEncode(msgId);
}

class ChatAck {
  ChatAck._({
    required this.conversationId,
    required this.msgId,
    required this.ackerId,
    required this.timestamp,
    required this.signed,
    required this.signature,
  });

  final Uint8List conversationId;
  final Uint8List msgId;
  final Uint8List ackerId;
  final DateTime timestamp;
  final Uint8List signed;
  final Uint8List signature;

  Uint8List get payload => (FieldWriter()
        ..field(signed)
        ..field(signature))
      .take();
}

Future<OutgoingMessage> composeMessage({
  required Identity author,
  required ContactCard recipient,
  required int seq,
  required List<int> body,
  DateTime? now,
}) async {
  if (body.length > maxMessageBody) {
    throw ProtocolException(
      'a message body is at most $maxMessageBody bytes, got ${body.length}',
    );
  }
  if (seq < 1) {
    throw const ProtocolException('a sequence number starts at 1');
  }

  final conversationId = conversationIdOf(author.id, recipient.id);
  final timestamp = (now ?? DateTime.now()).toUtc();
  final messageKey = _randomBytes(aesKeyLength, Random.secure());

  final sealedBody = aesGcmSeal(
    key: messageKey,
    nonce: Uint8List(gcmNonceLength),
    associatedData: Uint8List(0),
    plaintext: body,
  );

  final ephemeral = generateKeyPair();
  final ephemeralPublicKey = encodePublicKey(ephemeral.publicKey);
  final wrapKey = _wrapKey(
    own: ephemeral.privateKey,
    peerPublicKey: recipient.agreementPublicKey,
    ephemeralPublicKey: ephemeralPublicKey,
  );
  final keysEntry = (FieldWriter()
        ..raw(rawId(recipient.id))
        ..raw(ephemeralPublicKey)
        ..raw(aesGcmSeal(
          key: wrapKey,
          nonce: Uint8List(gcmNonceLength),
          associatedData: Uint8List(0),
          plaintext: messageKey,
        )))
      .take();

  final signed = (FieldWriter()
        ..raw(utf8.encode(messageDomain))
        ..field(conversationId)
        ..field(rawId(author.id))
        ..field(_uint64(seq))
        ..field(int64(timestamp.millisecondsSinceEpoch))
        ..field(keysEntry)
        ..field(sealedBody))
      .take();

  return OutgoingMessage._(
    conversationId: conversationId,
    seq: seq,
    timestamp: timestamp,
    signed: signed,
    signature: await author.sign(signed),
  );
}

ChatMessage openMessage({
  required Identity recipient,
  required ContactCard author,
  required Uint8List payload,
}) {
  final (signed, signature) = _splitPayload(payload);
  _verify(author, signed, signature);

  final reader = FieldReader(signed);
  _expectDomain(reader, messageDomain);

  final conversationId = reader.field();
  if (!constantTimeEquals(
    conversationId,
    conversationIdOf(recipient.id, author.id),
  )) {
    throw const MessageAuthenticityException(
      'the message belongs to another conversation',
    );
  }
  final authorId = reader.field();
  if (!constantTimeEquals(authorId, rawId(author.id))) {
    throw const MessageAuthenticityException(
      'the message names another author',
    );
  }
  final seq = _readUint64(reader.field());
  if (seq < 1) {
    throw const ProtocolException('a sequence number starts at 1');
  }
  final timestamp = _readTimestamp(reader.field());

  final keys = reader.field();
  if (keys.length != keysEntryLength) {
    throw const ProtocolException('the keys field must hold exactly one entry');
  }
  if (!constantTimeEquals(keys.sublist(0, idLength), rawId(recipient.id))) {
    throw const MessageAuthenticityException(
      'the message key is wrapped for another identity',
    );
  }
  final sealedBody = reader.field();
  reader.expectEnd();
  if (sealedBody.length < gcmTagLength ||
      sealedBody.length > maxMessageBody + gcmTagLength) {
    throw const ProtocolException('the sealed body has an invalid length');
  }

  final ephemeralPublicKey = keys.sublist(
    idLength,
    idLength + publicKeyLength,
  );
  final wrapKey = _wrapKey(
    own: recipient.agreementKey,
    peerPublicKey: ephemeralPublicKey,
    ephemeralPublicKey: ephemeralPublicKey,
  );
  final messageKey = aesGcmOpen(
    key: wrapKey,
    nonce: Uint8List(gcmNonceLength),
    associatedData: Uint8List(0),
    ciphertext: keys.sublist(idLength + publicKeyLength),
  );
  final body = aesGcmOpen(
    key: messageKey,
    nonce: Uint8List(gcmNonceLength),
    associatedData: Uint8List(0),
    ciphertext: sealedBody,
  );

  return ChatMessage._(
    conversationId: conversationId,
    authorId: authorId,
    seq: seq,
    timestamp: timestamp,
    body: body,
    signed: signed,
  );
}

Future<ChatAck> composeAck({
  required Identity acker,
  required ChatMessage message,
  DateTime? now,
}) async {
  final timestamp = (now ?? DateTime.now()).toUtc();
  final signed = (FieldWriter()
        ..raw(utf8.encode(ackDomain))
        ..field(message.conversationId)
        ..field(message.msgId)
        ..field(rawId(acker.id))
        ..field(int64(timestamp.millisecondsSinceEpoch)))
      .take();
  return ChatAck._(
    conversationId: message.conversationId,
    msgId: message.msgId,
    ackerId: rawId(acker.id),
    timestamp: timestamp,
    signed: signed,
    signature: await acker.sign(signed),
  );
}

ChatAck openAck({
  required Identity author,
  required ContactCard acker,
  required Uint8List payload,
}) {
  final (signed, signature) = _splitPayload(payload);
  _verify(acker, signed, signature);

  final reader = FieldReader(signed);
  _expectDomain(reader, ackDomain);

  final conversationId = reader.field();
  if (!constantTimeEquals(
    conversationId,
    conversationIdOf(author.id, acker.id),
  )) {
    throw const MessageAuthenticityException(
      'the ack belongs to another conversation',
    );
  }
  final msgId = reader.field();
  if (msgId.length != idLength) {
    throw const ProtocolException('a message id must be 32 bytes');
  }
  final ackerId = reader.field();
  if (!constantTimeEquals(ackerId, rawId(acker.id))) {
    throw const MessageAuthenticityException('the ack names another acker');
  }
  final timestamp = _readTimestamp(reader.field());
  reader.expectEnd();

  return ChatAck._(
    conversationId: conversationId,
    msgId: msgId,
    ackerId: ackerId,
    timestamp: timestamp,
    signed: signed,
    signature: signature,
  );
}

(Uint8List, Uint8List) _splitPayload(Uint8List payload) {
  final reader = FieldReader(payload);
  final signed = reader.field();
  final signature = reader.field();
  reader.expectEnd();
  if (signature.length != signatureLength) {
    throw const MessageAuthenticityException('a signature must be 64 bytes');
  }
  return (signed, signature);
}

void _verify(ContactCard signer, Uint8List signed, Uint8List signature) {
  final valid = verifyMessage(
    key: decodePublicKey(signer.signingPublicKey),
    message: signed,
    signature: signature,
  );
  if (!valid) {
    throw const MessageAuthenticityException(
      'the signature does not verify under the contact signing key',
    );
  }
}

void _expectDomain(FieldReader reader, String domain) {
  final expected = utf8.encode(domain);
  if (!constantTimeEquals(reader.raw(expected.length), expected)) {
    throw const MessageAuthenticityException('wrong domain prefix');
  }
}

Uint8List _wrapKey({
  required ECPrivateKey own,
  required List<int> peerPublicKey,
  required List<int> ephemeralPublicKey,
}) {
  return hkdfSha256(
    secret: agreedSecret(key: own, peer: decodePublicKey(peerPublicKey)),
    salt: ephemeralPublicKey,
    info: utf8.encode(messageKeyDomain),
  );
}

Uint8List _uint64(int value) {
  final out = Uint8List(8);
  ByteData.view(out.buffer).setUint64(0, value);
  return out;
}

int _readUint64(Uint8List bytes) {
  if (bytes.length != 8) {
    throw const ProtocolException('expected 8 bytes for a sequence number');
  }
  return ByteData.sublistView(bytes).getUint64(0);
}

DateTime _readTimestamp(Uint8List bytes) {
  final milliseconds = readInt64(bytes);
  if (milliseconds < -_maxMillisecondsSinceEpoch ||
      milliseconds > _maxMillisecondsSinceEpoch) {
    throw const ProtocolException('the timestamp is out of range');
  }
  return DateTime.fromMillisecondsSinceEpoch(milliseconds, isUtc: true);
}

Uint8List _randomBytes(int length, Random random) =>
    Uint8List.fromList(List<int>.generate(length, (_) => random.nextInt(256)));

int _compare(List<int> a, List<int> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return a[i] - b[i];
    }
  }
  return 0;
}
