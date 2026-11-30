import 'package:flutter_test/flutter_test.dart';
import 'package:p2pchat/app_identity.dart';

void main() {
  test('the software identity is off unless the build enables it', () {
    expect(softwareIdentityEnabled, isFalse);
  });
}
