import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p2pchat/secure_enclave_signing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SecureEnclaveSigning', () {
    const channelName = 'fr.epita.p2pchat/secure_enclave_signing';
    const messengerChannel = MethodChannel(channelName);

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(messengerChannel, null);
    });

    test('createIdentity accepts a 65-byte x963 public key', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(const MethodChannel(channelName), (
        call,
      ) async {
        if (call.method == 'isAvailable') return true;
        if (call.method == 'createIdentity') {
          return <Object?, Object?>{
            'signingPublicKey': Uint8List.fromList(
              List<int>.filled(65, 0)..[0] = 0x04,
            ),
            'agreementSeed': Uint8List.fromList(List<int>.filled(32, 0)),
          };
        }
        return null;
      });

      final keys = await SecureEnclaveSigning().createIdentity();

      expect(keys.publicSigningKey, hasLength(65));
      expect(keys.publicSigningKey.first, 0x04);
    });

    test('createIdentity rejects a malformed public key', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel(channelName),
        (call) async => <Object?, Object?>{
          'signingPublicKey': Uint8List.fromList(List<int>.filled(64, 0)),
          'agreementSeed': Uint8List.fromList(List<int>.filled(32, 0)),
        },
      );

      await expectLater(
        SecureEnclaveSigning().createIdentity(),
        throwsA(
          isA<SecureEnclaveSigningException>().having(
            (error) => error.code,
            'code',
            'invalid-public-key',
          ),
        ),
      );
    });

    test('missing native plugin becomes an explicit signing error', () async {
      await expectLater(
        SecureEnclaveSigning().createIdentity(),
        throwsA(
          isA<SecureEnclaveSigningException>().having(
            (error) => error.code,
            'code',
            'native-plugin-unavailable',
          ),
        ),
      );
    });

    test('signDigest rejects a digest that is not 32 bytes', () async {
      await expectLater(
        SecureEnclaveSigning().signDigest(Uint8List(31)),
        throwsA(
          isA<SecureEnclaveSigningException>().having(
            (error) => error.code,
            'code',
            'invalid-digest',
          ),
        ),
      );
    });

    test('signDigest returns exactly 64 signature bytes', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel(channelName),
        (call) async => Uint8List.fromList(List<int>.filled(64, 0xA5)),
      );

      final signature = await SecureEnclaveSigning().signDigest(Uint8List(32));

      expect(signature, hasLength(64));
      expect(signature.every((byte) => byte == 0xA5), isTrue);
    });

    test('createIdentity returns a 32-byte scalar agreement key', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        messengerChannel,
        (call) async => <Object?, Object?>{
          'signingPublicKey': Uint8List.fromList(
            List<int>.filled(65, 0)..[0] = 0x04,
          ),
          'agreementSeed': Uint8List(32)..[31] = 1,
        },
      );

      final result = await SecureEnclaveSigning().createIdentity();

      expect(result.agreementSeed, hasLength(32));
    });

    test('agreement key must be 32 bytes', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        messengerChannel,
        (call) async => <Object?, Object?>{
          'signingPublicKey': Uint8List.fromList(
            List<int>.filled(65, 0)..[0] = 0x04,
          ),
          'agreementSeed': Uint8List(31)..[30] = 1,
        },
      );

      await expectLater(
        SecureEnclaveSigning().createIdentity(),
        throwsA(
          isA<SecureEnclaveSigningException>().having(
            (error) => error.code,
            'code',
            'invalid-agreement-key',
          ),
        ),
      );
    });

    test(
      'availability and key creation failures are separate results',
      () async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(messengerChannel, (call) async {
          if (call.method == 'isAvailable') {
            return true;
          }
          throw PlatformException(
            code: 'key-creation-failed',
            message: 'creation failed',
          );
        });

        final signing = SecureEnclaveSigning();
        expect(await signing.isAvailable, isTrue);
        await expectLater(
          signing.createIdentity(),
          throwsA(
            isA<SecureEnclaveSigningException>().having(
              (error) => error.code,
              'code',
              'key-creation-failed',
            ),
          ),
        );
      },
    );

    test('native PlatformException codes remain distinguishable', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel(channelName),
        (call) async => throw PlatformException(
          code: 'key-creation-failed',
          message: 'creation failed',
        ),
      );

      await expectLater(
        SecureEnclaveSigning().createIdentity(),
        throwsA(
          isA<SecureEnclaveSigningException>().having(
            (error) => error.code,
            'code',
            'key-creation-failed',
          ),
        ),
      );
    });

    test('getOrCreateStorageKey accepts a 32-byte key', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(messengerChannel, (call) async {
        expect(call.method, 'getOrCreateStorageKey');
        return Uint8List.fromList(List<int>.filled(32, 7));
      });

      final key = await SecureEnclaveSigning().getOrCreateStorageKey();
      expect(key, hasLength(32));
    });

    test('getOrCreateStorageKey rejects a malformed key', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        messengerChannel,
        (call) async => Uint8List.fromList(List<int>.filled(16, 7)),
      );

      await expectLater(
        SecureEnclaveSigning().getOrCreateStorageKey(),
        throwsA(
          isA<SecureEnclaveSigningException>().having(
            (error) => error.code,
            'code',
            'invalid-storage-key',
          ),
        ),
      );
    });

    test('excludeFromBackup calls the channel with the given path', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String? receivedPath;
      messenger.setMockMethodCallHandler(messengerChannel, (call) async {
        expect(call.method, 'excludeFromBackup');
        receivedPath = call.arguments as String;
        return true;
      });

      await SecureEnclaveSigning().excludeFromBackup('/tmp/store.json');
      expect(receivedPath, '/tmp/store.json');
    });

    test('excludeFromBackup surfaces a native failure', () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        messengerChannel,
        (call) async => throw PlatformException(
          code: 'exclude-from-backup-failed',
          message: 'could not set the flag',
        ),
      );

      await expectLater(
        SecureEnclaveSigning().excludeFromBackup('/tmp/store.json'),
        throwsA(
          isA<SecureEnclaveSigningException>().having(
            (error) => error.code,
            'code',
            'exclude-from-backup-failed',
          ),
        ),
      );
    });
  });
}
