import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:registry_client/registry_client.dart';
import 'package:registry_client/src/crypto.dart';
import 'package:test/test.dart';

void main() {
  test('the external signer path derives the same id as the software path',
      () async {
    final signingSeed = List<int>.filled(scalarLength, 0x11);
    final agreementSeed = List<int>.filled(scalarLength, 0x22);

    final software = await Identity.fromSeeds(
      signingSeed: signingSeed,
      agreementSeed: agreementSeed,
    );
    final signingKey = privateKeyFromScalar(signingSeed);

    final delegated = await Identity.fromExternalSigner(
      signingPublicKey: software.signingPublicKey,
      agreementSeed: agreementSeed,
      signDigest: (digest) async => _signDigest(signingKey, digest),
    );

    expect(delegated.id, software.id);
    expect(delegated.signingPublicKey, software.signingPublicKey);
    expect(delegated.agreementPublicKey, software.agreementPublicKey);
    expect(delegated.card, software.card);
  });

  test('a signature from the external signer path verifies like a software one',
      () async {
    final signingSeed = List<int>.filled(scalarLength, 0x11);
    final agreementSeed = List<int>.filled(scalarLength, 0x22);

    final software = await Identity.fromSeeds(
      signingSeed: signingSeed,
      agreementSeed: agreementSeed,
    );
    final signingKey = privateKeyFromScalar(signingSeed);

    final delegated = await Identity.fromExternalSigner(
      signingPublicKey: software.signingPublicKey,
      agreementSeed: agreementSeed,
      signDigest: (digest) async => _signDigest(signingKey, digest),
    );

    final message = <int>[1, 2, 3, 4];
    final signature = await delegated.sign(message);

    expect(
      verifyMessage(
        key: decodePublicKey(software.signingPublicKey),
        message: message,
        signature: signature,
      ),
      isTrue,
    );
  });
}

Uint8List _signDigest(ECPrivateKey key, Uint8List digest) {
  final signer = ECDSASigner(null, HMac(SHA256Digest(), 64))
    ..init(
      true,
      ParametersWithRandom(
        PrivateKeyParameter<ECPrivateKey>(key),
        newSecureRandom(),
      ),
    );

  final signature = signer.generateSignature(digest) as ECSignature;

  return Uint8List(signatureLength)
    ..setRange(0, scalarLength, scalarToBytes(signature.r))
    ..setRange(scalarLength, signatureLength, scalarToBytes(signature.s));
}
