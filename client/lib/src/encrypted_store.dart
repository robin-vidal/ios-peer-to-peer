import 'dart:convert';
import 'dart:typed_data';

import 'crypto.dart';
import 'exceptions.dart';

/// Seals and opens a JSON-shaped blob for storage at rest with AES-256-GCM.
///
/// The on-disk envelope is `{"version":1,"nonce":...,"ciphertext":...}`; the
/// plaintext it wraps is never written on its own, so a file read off disk
/// without the key is neither valid JSON nor readable. [context] binds the
/// ciphertext to its purpose (a conversation id, say) so one encrypted
/// file's contents cannot be silently substituted for another's.
class EncryptedBlobCodec {
  const EncryptedBlobCodec({required this.key, required this.context});

  final Uint8List key;
  final List<int> context;

  String seal(String plaintext) {
    final nonce = newSecureRandom().nextBytes(gcmNonceLength);
    final sealed = aesGcmSeal(
      key: key,
      nonce: nonce,
      associatedData: context,
      plaintext: utf8.encode(plaintext),
    );
    return jsonEncode({
      'version': 1,
      'nonce': base64.encode(nonce),
      'ciphertext': base64.encode(sealed),
    });
  }

  String open(String envelope) {
    final Object? json;
    try {
      json = jsonDecode(envelope);
    } on FormatException {
      throw const ProtocolException('corrupt encrypted store');
    }
    if (json is! Map<String, dynamic> || json['version'] != 1) {
      throw const ProtocolException('unsupported encrypted store');
    }
    final nonce = json['nonce'];
    final ciphertext = json['ciphertext'];
    if (nonce is! String || ciphertext is! String) {
      throw const ProtocolException('corrupt encrypted store');
    }
    final Uint8List nonceBytes;
    final Uint8List ciphertextBytes;
    try {
      nonceBytes = base64.decode(nonce);
      ciphertextBytes = base64.decode(ciphertext);
    } on FormatException {
      throw const ProtocolException('corrupt encrypted store');
    }
    final opened = aesGcmOpen(
      key: key,
      nonce: nonceBytes,
      associatedData: context,
      ciphertext: ciphertextBytes,
    );
    return utf8.decode(opened);
  }
}
