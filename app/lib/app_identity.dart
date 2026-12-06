import 'package:flutter/foundation.dart';
import 'package:registry_client/registry_client.dart';

import 'secure_enclave_signing.dart';

const bool softwareIdentityEnabled =
    kDebugMode && bool.fromEnvironment('P2P_SOFTWARE_IDENTITY');

Future<Identity> createAppIdentity({
  SecureEnclaveSigning? signing,
  bool softwareIdentity = softwareIdentityEnabled,
}) async {
  if (kDebugMode && softwareIdentity) {
    return Identity.generate();
  }

  final secureSigning = signing ?? SecureEnclaveSigning();
  secureSigning.keyChanged = false;
  if (!await secureSigning.isAvailable) {
    throw const SecureEnclaveSigningException(
      'secure-hardware-unavailable',
      'A hardware-backed P-256 signing key is not available on this device.',
    );
  }

  KeyPair keyPair;
  try {
    keyPair = await secureSigning.getIdentity();
  } on SecureEnclaveSigningException {
    keyPair = await secureSigning.createIdentity();
  }

  return Identity.fromExternalSigner(
    signingPublicKey: keyPair.publicSigningKey,
    agreementSeed: keyPair.agreementSeed,
    signDigest: secureSigning.signDigest,
  );
}
