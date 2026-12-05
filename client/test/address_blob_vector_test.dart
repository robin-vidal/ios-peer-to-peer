import 'package:registry_client/registry_client.dart';
import 'package:registry_client/src/codec.dart';
import 'package:test/test.dart';

const int _publishedAtMilliseconds = 1795000000000;

const String _knownBlobHex =
    '0457e977f6db7e33c3fe7acf2842ed987009caf56d458682fca447b7d3d762ab'
    '34c5ab3770ba573bdff5414065640ffb5b346dfa84dec4db4d68e5f59cc471c2'
    'ec0112c9b36c66e910b1200f8458d9686973f599dab12988cf8f3f172fb7c9d5'
    'bcc01e6106b9035d77fcd11d9cb77b7b6ff1c7b80598cfa7e0c4ca9ec346802f'
    '3f85e050f2d73a344b95b3a2aaf84bf5f6d17ee54e980f3dfdfe5ea6aeec63a9'
    'c254171874e99c45088b13e23d0db7a3c61d512585195cf779f8385a346d5a8c'
    '5da1485d714deb89b06b62e12cd1b5';

void main() {
  test('a known address blob still opens to the same address', () async {
    final alice = await Identity.fromSeeds(
      signingSeed: List<int>.filled(32, 0x11),
      agreementSeed: List<int>.filled(32, 0x22),
    );
    final bob = await Identity.fromSeeds(
      signingSeed: List<int>.filled(32, 0x33),
      agreementSeed: List<int>.filled(32, 0x44),
    );

    final opened = await AddressBlob.open(
      recipient: bob,
      author: alice.card,
      blob: hexDecode(_knownBlobHex),
      now: DateTime.fromMillisecondsSinceEpoch(
        _publishedAtMilliseconds,
        isUtc: true,
      ).add(const Duration(minutes: 1)),
    );

    expect(opened.address, const PeerAddress(host: '192.168.1.42', port: 9000));
    expect(opened.publishedAt.millisecondsSinceEpoch, _publishedAtMilliseconds);
  });
}
