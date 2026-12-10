import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p2pchat/app_identity.dart';
import 'package:p2pchat/secure_enclave_signing.dart';
import 'package:registry_client/registry_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('fr.epita.p2pchat/secure_enclave_signing');

  setUp(() {
    SecureEnclaveSigning.isAuth = true;
  });

  tearDown(() {
    SecureEnclaveSigning.isAuth = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'app identity uses enclave public key and delegates digest signing',
    () async {
      final softwareIdentity = await Identity.generate();
      final agreementSeed = Uint8List(32)..[31] = 1;
      Uint8List? signedDigest;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'isAvailable':
                return true;
              case 'createIdentity':
                return <Object?, Object?>{
                  'signingPublicKey': softwareIdentity.signingPublicKey,
                  'agreementSeed': agreementSeed,
                };
              case 'signDigest':
                signedDigest = call.arguments as Uint8List;
                return Uint8List(64);
              default:
                return null;
            }
          });

      final identity = await createAppIdentity(
        signing: SecureEnclaveSigning(),
        softwareIdentity: false,
      );
      final signature = await identity.sign(<int>[1, 2, 3]);

      expect(identity.signingPublicKey, softwareIdentity.signingPublicKey);
      expect(identity.agreementPublicKey, hasLength(65));
      expect(signedDigest, hasLength(32));
      expect(signature, hasLength(64));
      await expectLater(identity.toJson(), throwsA(isA<ProtocolException>()));
    },
  );

  test(
    'app identity refuses to initialize without hardware-backed signing',
    () async {
      var keyCreationCalled = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'isAvailable') return false;
            keyCreationCalled = true;
            return null;
          });

      await expectLater(
        createAppIdentity(
          signing: SecureEnclaveSigning(),
          softwareIdentity: false,
        ),
        throwsA(
          isA<SecureEnclaveSigningException>().having(
            (error) => error.code,
            'code',
            'secure-hardware-unavailable',
          ),
        ),
      );
      expect(keyCreationCalled, isFalse);
    },
  );

  test('a missing identity is reported as absent', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'isAvailable') return true;
          throw PlatformException(code: 'key-not-found');
        });

    final identity = await getAppIdentity(
      signing: SecureEnclaveSigning(),
      softwareIdentity: false,
    );

    expect(identity, isNull);
  });

  test('other load failures surface and never create an identity', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'isAvailable') return true;
          throw PlatformException(code: 'key-load-failed');
        });

    await expectLater(
      getAppIdentity(signing: SecureEnclaveSigning(), softwareIdentity: false),
      throwsA(
        isA<SecureEnclaveSigningException>().having(
          (error) => error.code,
          'code',
          'key-load-failed',
        ),
      ),
    );
    expect(calls, isNot(contains('createIdentity')));
  });
}
