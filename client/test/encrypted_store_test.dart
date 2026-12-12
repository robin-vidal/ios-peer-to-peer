import 'dart:convert';
import 'dart:typed_data';

import 'package:registry_client/registry_client.dart';
import 'package:test/test.dart';

Uint8List key(int fill) => Uint8List.fromList(List<int>.filled(32, fill));

void main() {
  test('a sealed blob opens back to the same plaintext', () {
    final codec = EncryptedBlobCodec(key: key(1), context: utf8.encode('x'));
    final envelope = codec.seal('{"hello":"world"}');
    expect(codec.open(envelope), '{"hello":"world"}');
  });

  test('the envelope on disk is not the plaintext', () {
    final codec = EncryptedBlobCodec(key: key(1), context: utf8.encode('x'));
    final plaintext = '{"secret":"do not leak this"}';
    final envelope = codec.seal(plaintext);
    expect(envelope, isNot(contains('secret')));
    expect(envelope, isNot(contains('do not leak this')));

    final asJson = jsonDecode(envelope) as Map<String, dynamic>;
    expect(asJson.keys.toSet(), {'version', 'nonce', 'ciphertext'});
  });

  test('a flipped ciphertext byte is rejected', () {
    final codec = EncryptedBlobCodec(key: key(1), context: utf8.encode('x'));
    final envelope = codec.seal('{"a":1}');
    final json = jsonDecode(envelope) as Map<String, dynamic>;
    final bytes = base64.decode(json['ciphertext'] as String);
    bytes[0] ^= 0xff;
    json['ciphertext'] = base64.encode(bytes);

    expect(() => codec.open(jsonEncode(json)), throwsA(isA<Exception>()));
  });

  test('the wrong key cannot open a sealed blob', () {
    final sealed = EncryptedBlobCodec(
      key: key(1),
      context: utf8.encode('x'),
    ).seal('{"a":1}');
    final wrongKey = EncryptedBlobCodec(key: key(2), context: utf8.encode('x'));

    expect(() => wrongKey.open(sealed), throwsA(isA<Exception>()));
  });

  test('a mismatched context cannot open a sealed blob', () {
    final sealed = EncryptedBlobCodec(
      key: key(1),
      context: utf8.encode('outbox'),
    ).seal('{"a":1}');
    final otherContext = EncryptedBlobCodec(
      key: key(1),
      context: utf8.encode('ledger'),
    );

    expect(() => otherContext.open(sealed), throwsA(isA<Exception>()));
  });

  test('garbage input is refused, not crashed on', () {
    final codec = EncryptedBlobCodec(key: key(1), context: utf8.encode('x'));
    expect(() => codec.open('not json'), throwsA(isA<Exception>()));
    expect(() => codec.open('{"version":2}'), throwsA(isA<Exception>()));
    expect(
      () => codec.open('{"version":1,"nonce":1,"ciphertext":"=="}'),
      throwsA(isA<Exception>()),
    );
  });
}
