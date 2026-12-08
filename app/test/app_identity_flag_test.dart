import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p2pchat/app_identity.dart';
import 'package:p2pchat/secure_enclave_signing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('fr.epita.p2pchat/secure_enclave_signing');
  final nativeCalls = <String>[];

  setUp(() {
    nativeCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          nativeCalls.add(call.method);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('the software identity follows the define in a debug build', () {
    expect(
      softwareIdentityEnabled,
      const bool.fromEnvironment('P2P_SOFTWARE_IDENTITY'),
    );
  });

  test(
    'the software branch builds a serializable identity without the enclave',
    () async {
      final identity = await createAppIdentity(
        signing: SecureEnclaveSigning(),
        softwareIdentity: true,
      );

      expect(identity.id, hasLength(64));
      expect(await identity.toJson(), isA<Map<String, String>>());
      expect(nativeCalls, isEmpty);
    },
  );

  test('the software branch generates a new identity at each launch', () async {
    final first = await createAppIdentity(softwareIdentity: true);
    final second = await createAppIdentity(softwareIdentity: true);

    expect(first.id, isNot(second.id));
  });

  test(
    'the enclave branch is taken when the software identity is off',
    () async {
      await expectLater(
        createAppIdentity(
          signing: SecureEnclaveSigning(),
          softwareIdentity: false,
        ),
        throwsA(isA<SecureEnclaveSigningException>()),
      );
      expect(nativeCalls, contains('isAvailable'));
    },
  );
}
