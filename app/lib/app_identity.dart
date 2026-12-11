import 'package:flutter/foundation.dart';
import 'package:registry_client/registry_client.dart';

import 'secure_enclave_signing.dart';

const bool softwareIdentityEnabled =
    kDebugMode && bool.fromEnvironment('P2P_SOFTWARE_IDENTITY');

Future<Identity?> getAppIdentity({
  SecureEnclaveSigning? signing,
  bool softwareIdentity = softwareIdentityEnabled,
}) async {
  if (kDebugMode && softwareIdentity) {
    return Identity.generate();
  }

  final secureSigning = signing ?? SecureEnclaveSigning();
  if (!await secureSigning.isAvailable) {
    throw const SecureEnclaveSigningException(
      'secure-hardware-unavailable',
      'A hardware-backed P-256 signing key is not available on this device.',
    );
  }

  try {
    final keyPair = await secureSigning.getIdentity();
    return await Identity.fromExternalSigner(
      signingPublicKey: keyPair.publicSigningKey,
      agreementSeed: keyPair.agreementSeed,
      signDigest: secureSigning.signDigest,
    );
  } on SecureEnclaveSigningException catch (error) {
    if (error.code == 'key-not-found') return null;
    rethrow;
  }
}

Future<Identity> createAppIdentity({
  SecureEnclaveSigning? signing,
  bool softwareIdentity = softwareIdentityEnabled,
}) async {
  if (kDebugMode && softwareIdentity) {
    return Identity.generate();
  }

  final secureSigning = signing ?? SecureEnclaveSigning();
  if (!await secureSigning.isAvailable) {
    throw const SecureEnclaveSigningException(
      'secure-hardware-unavailable',
      'A hardware-backed P-256 signing key is not available on this device.',
    );
  }

  final keyPair = await secureSigning.createIdentity();

  return Identity.fromExternalSigner(
    signingPublicKey: keyPair.publicSigningKey,
    agreementSeed: keyPair.agreementSeed,
    signDigest: secureSigning.signDigest,
  );
}
