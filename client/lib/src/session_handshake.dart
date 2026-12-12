import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' show ECPrivateKey, ECPublicKey;

import 'codec.dart';
import 'crypto.dart';
import 'exceptions.dart';

const String helloDomain = 'ios-session-hello-v1';
const String replyDomain = 'ios-session-reply-v1';
const String transcriptDomain = 'ios-session-v1';

const int sessionIdLength = 16;
const int confirmationLength = 32;
const int _rawIdLength = 32;

const int helloLength =
    4 + _rawIdLength + 4 + publicKeyLength + 4 + signatureLength;
const int replyLength =
    4 + publicKeyLength + 4 + signatureLength + 4 + confirmationLength;
const int confirmLength = 4 + confirmationLength;

/// The keys one side holds once the handshake of session.md completes.
class SessionKeys {
  SessionKeys({
    required this.sendKey,
    required this.receiveKey,
    required this.sessionId,
  });

  final Uint8List sendKey;
  final Uint8List receiveKey;
  final Uint8List sessionId;

  void wipe() {
    _zero(sendKey);
    _zero(receiveKey);
    _zero(sessionId);
  }
}

/// Everything the key schedule derives, before the confirmations are checked.
class HandshakeSecrets {
  HandshakeSecrets._({
    required this.dialerToListener,
    required this.listenerToDialer,
    required this.confirmDialer,
    required this.confirmListener,
    required this.sessionId,
  });

  final Uint8List dialerToListener;
  final Uint8List listenerToDialer;
  final Uint8List confirmDialer;
  final Uint8List confirmListener;
  final Uint8List sessionId;

  SessionKeys keysForDialer() => SessionKeys(
        sendKey: Uint8List.fromList(dialerToListener),
        receiveKey: Uint8List.fromList(listenerToDialer),
        sessionId: Uint8List.fromList(sessionId),
      );

  SessionKeys keysForListener() => SessionKeys(
        sendKey: Uint8List.fromList(listenerToDialer),
        receiveKey: Uint8List.fromList(dialerToListener),
        sessionId: Uint8List.fromList(sessionId),
      );

  void wipe() {
    _zero(dialerToListener);
    _zero(listenerToDialer);
    _zero(confirmDialer);
    _zero(confirmListener);
    _zero(sessionId);
  }
}

HandshakeSecrets deriveHandshakeSecrets({
  required ECPrivateKey ownEphemeral,
  required ECPublicKey peerEphemeral,
  required List<int> dialerId,
  required List<int> listenerId,
  required List<int> dialerEphemeral,
  required List<int> listenerEphemeral,
}) {
  final shared = agreedSecret(key: ownEphemeral, peer: peerEphemeral);
  final transcript = (FieldWriter()
        ..raw(ascii.encode(transcriptDomain))
        ..field(dialerId)
        ..field(listenerId)
        ..field(dialerEphemeral)
        ..field(listenerEphemeral))
      .take();
  final salt = sha256Of(transcript);

  Uint8List expand(String label, int length) => hkdfSha256(
        secret: shared,
        salt: salt,
        info: ascii.encode('$transcriptDomain $label'),
        length: length,
      );

  try {
    return HandshakeSecrets._(
      dialerToListener: expand('d2l', aesKeyLength),
      listenerToDialer: expand('l2d', aesKeyLength),
      confirmDialer: expand('confirm d', confirmationLength),
      confirmListener: expand('confirm l', confirmationLength),
      sessionId: expand('id', sessionIdLength),
    );
  } finally {
    _zero(shared);
  }
}

Uint8List helloSigned({
  required List<int> dialerId,
  required List<int> listenerId,
  required List<int> dialerEphemeral,
}) =>
    (FieldWriter()
          ..raw(ascii.encode(helloDomain))
          ..field(dialerId)
          ..field(listenerId)
          ..field(dialerEphemeral))
        .take();

Uint8List replySigned({
  required List<int> dialerId,
  required List<int> listenerId,
  required List<int> dialerEphemeral,
  required List<int> listenerEphemeral,
}) =>
    (FieldWriter()
          ..raw(ascii.encode(replyDomain))
          ..field(dialerId)
          ..field(listenerId)
          ..field(dialerEphemeral)
          ..field(listenerEphemeral))
        .take();

/// Step 1, sent by the dialer.
class HandshakeHello {
  HandshakeHello({
    required this.dialerId,
    required this.ephemeral,
    required this.signature,
  });

  factory HandshakeHello.decode(Uint8List payload) {
    _expectLength(payload, helloLength, 'step 1');
    final reader = FieldReader(payload);
    final hello = HandshakeHello(
      dialerId: _sized(reader.field(), _rawIdLength, 'step 1 id'),
      ephemeral: _sized(reader.field(), publicKeyLength, 'step 1 ephemeral'),
      signature: _sized(reader.field(), signatureLength, 'step 1 signature'),
    );
    reader.expectEnd();
    return hello;
  }

  final Uint8List dialerId;
  final Uint8List ephemeral;
  final Uint8List signature;

  Uint8List encode() => (FieldWriter()
        ..field(dialerId)
        ..field(ephemeral)
        ..field(signature))
      .take();
}

/// Step 2, sent by the listener.
class HandshakeReply {
  HandshakeReply({
    required this.ephemeral,
    required this.signature,
    required this.confirmation,
  });

  factory HandshakeReply.decode(Uint8List payload) {
    _expectLength(payload, replyLength, 'step 2');
    final reader = FieldReader(payload);
    final reply = HandshakeReply(
      ephemeral: _sized(reader.field(), publicKeyLength, 'step 2 ephemeral'),
      signature: _sized(reader.field(), signatureLength, 'step 2 signature'),
      confirmation:
          _sized(reader.field(), confirmationLength, 'step 2 confirmation'),
    );
    reader.expectEnd();
    return reply;
  }

  final Uint8List ephemeral;
  final Uint8List signature;
  final Uint8List confirmation;

  Uint8List encode() => (FieldWriter()
        ..field(ephemeral)
        ..field(signature)
        ..field(confirmation))
      .take();
}

/// Step 3, sent by the dialer.
class HandshakeConfirm {
  HandshakeConfirm(this.confirmation);

  factory HandshakeConfirm.decode(Uint8List payload) {
    _expectLength(payload, confirmLength, 'step 3');
    final reader = FieldReader(payload);
    final confirm = HandshakeConfirm(
      _sized(reader.field(), confirmationLength, 'step 3 confirmation'),
    );
    reader.expectEnd();
    return confirm;
  }

  final Uint8List confirmation;

  Uint8List encode() => (FieldWriter()..field(confirmation)).take();
}

/// Decodes a peer ephemeral and refuses one that equals any of [forbidden]:
/// the long term keys of both peers and the ephemeral this side generated.
ECPublicKey acceptEphemeral(
  List<int> bytes, {
  required Iterable<List<int>> forbidden,
}) {
  final key = decodePublicKey(bytes);
  for (final other in forbidden) {
    if (constantTimeEquals(bytes, other)) {
      throw const ProtocolException('the peer ephemeral reuses a known key');
    }
  }
  return key;
}

void _expectLength(Uint8List payload, int length, String step) {
  if (payload.length != length) {
    throw ProtocolException('$step must be $length bytes');
  }
}

Uint8List _sized(Uint8List bytes, int length, String name) {
  if (bytes.length != length) {
    throw ProtocolException('$name must be $length bytes');
  }
  return Uint8List.fromList(bytes);
}

void _zero(Uint8List bytes) => bytes.fillRange(0, bytes.length, 0);
