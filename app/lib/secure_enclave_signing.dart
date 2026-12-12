import 'package:flutter/services.dart';

class SecureEnclaveSigningException implements Exception {
  const SecureEnclaveSigningException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'SecureEnclaveSigningException($code): $message';
}

class KeyPair {
  KeyPair(this.publicSigningKey, this.agreementSeed) {
    if (publicSigningKey.length != 65) {
      throw const SecureEnclaveSigningException(
        'invalid-public-key',
        'The public key must be of size 65.',
      );
    }

    if (publicSigningKey.first != 0x04) {
      throw const SecureEnclaveSigningException(
        'invalid-public-key',
        'The public key must start by 0x04.',
      );
    }

    if (agreementSeed.length != 32) {
      throw const SecureEnclaveSigningException(
        'invalid-agreement-key',
        'The agreement seed must be of size 32.',
      );
    }
  }

  final List<int> publicSigningKey;
  final List<int> agreementSeed;
}

class SecureEnclaveSigning {
  SecureEnclaveSigning({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('fr.epita.p2pchat/secure_enclave_signing');

  final MethodChannel _channel;

  Future<bool> get isAvailable async {
    final value = await _invoke('isAvailable');
    if (value is! bool) {
      throw const SecureEnclaveSigningException(
        'invalid-native-result',
        'The native plugin returned an invalid availability result.',
      );
    }
    return value;
  }

  Future<KeyPair> getIdentity() async {
    final result = await _invokeMap('getIdentity');

    return KeyPair(
      Uint8List.fromList(result['signingPublicKey'] as List<int>),
      Uint8List.fromList(result['agreementSeed'] as List<int>),
    );
  }

  Future<KeyPair> createIdentity() async {
    final result = await _invokeMap('createIdentity');

    return KeyPair(
      Uint8List.fromList(result['signingPublicKey'] as List<int>),
      Uint8List.fromList(result['agreementSeed'] as List<int>),
    );
  }

  Future<Uint8List> signDigest(Uint8List digest) async {
    if (digest.length != 32) {
      throw const SecureEnclaveSigningException(
        'invalid-digest',
        'The signing digest must be exactly 32 bytes.',
      );
    }

    final signature = await _invoke('signDigest', digest);
    if (signature is! Uint8List && signature is! List<int>) {
      throw const SecureEnclaveSigningException(
        'invalid-signature',
        'The native plugin returned no signature.',
      );
    }

    final bytes = Uint8List.fromList(signature as List<int>);
    if (bytes.length != 64) {
      throw SecureEnclaveSigningException(
        'invalid-signature',
        'The signing signature must be exactly 64 bytes, got ${bytes.length}.',
      );
    }
    return bytes;
  }

  Future<void> deleteIdentity() async {
    await _invoke('deleteIdentity');
  }

  Future<Uint8List> getOrCreateStorageKey() async {
    final key = await _invoke('getOrCreateStorageKey');
    if (key is! Uint8List && key is! List<int>) {
      throw const SecureEnclaveSigningException(
        'invalid-storage-key',
        'The native plugin returned no storage key.',
      );
    }
    final bytes = Uint8List.fromList(key as List<int>);
    if (bytes.length != 32) {
      throw SecureEnclaveSigningException(
        'invalid-storage-key',
        'The storage key must be exactly 32 bytes, got ${bytes.length}.',
      );
    }
    return bytes;
  }

  Future<void> excludeFromBackup(String path) async {
    await _invoke('excludeFromBackup', path);
  }

  Future<Object?> _invoke(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException catch (error) {
      throw SecureEnclaveSigningException(
        'native-plugin-unavailable',
        'The native identity plugin is unavailable on this platform: ${error.message ?? method}.',
      );
    } on PlatformException catch (error) {
      throw SecureEnclaveSigningException(
        error.code,
        error.message ?? 'The native hardware-backed signing operation failed.',
      );
    }
  }

  Future<Map<Object?, Object?>> _invokeMap(String method) async {
    final result = await _invoke(method);
    if (result is! Map) {
      throw const SecureEnclaveSigningException(
        'invalid-native-result',
        'The native plugin returned an invalid result.',
      );
    }
    return result.cast<Object?, Object?>();
  }
}
