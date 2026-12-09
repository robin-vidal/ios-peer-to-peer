import 'package:flutter_test/flutter_test.dart';
import 'package:p2pchat/main.dart';
import 'package:p2pchat/pages/your_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('secure identity initialization errors are shown', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      consentSharedKey: true,
    });
    await tester.pumpWidget(
      MyApp(identityLoader: () async => throw StateError('creation failed')),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Secure identity setup failed: Bad state: creation failed'),
      findsOneWidget,
    );
  });
}
