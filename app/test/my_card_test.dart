import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:p2pchat/pages/my_card/my_card.dart';
import 'package:registry_client/registry_client.dart';

void main() {
  const channel = MethodChannel('fr.epita.p2pchat/secure_enclave_signing');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'opening my card reads the stored identity and never creates one',
    (tester) async {
      final stored = await Identity.generate();
      final calls = <String>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            switch (call.method) {
              case 'isAvailable':
                return true;
              case 'getIdentity':
                return <Object?, Object?>{
                  'signingPublicKey': stored.signingPublicKey,
                  'agreementSeed': Uint8List(32)..[31] = 1,
                };
              default:
                return null;
            }
          });

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: MyCard(188))),
      );
      await tester.pumpAndSettle();

      expect(calls, contains('getIdentity'));
      expect(calls, isNot(contains('createIdentity')));
    },
  );
}
