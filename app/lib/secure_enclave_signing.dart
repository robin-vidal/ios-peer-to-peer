import 'package:flutter/services.dart';

class SecureEnclaveSigningException implements Exception {
  const SecureEnclaveSigningException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'SecureEnclaveSigningException($code): $message';
}

class KeyPair {
  const KeyPair(this.publicSigningKey, this.agreementSeed);

  final List<int> publicSigningKey;
  final List<int> agreementSeed;
}

class SecureEnclaveSigning {
  SecureEnclaveSigning({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel('fr.epita.p2pchat/secure_enclave_signing');

  final MethodChannel _channel;
  bool keyChanged = false;

  static bool isAuth = false;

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
    final result = await _invokeMap('createOrLoad');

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
