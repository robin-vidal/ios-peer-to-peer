import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'crypto.dart';
import 'exceptions.dart';
import 'frame.dart';

class PeerCertificate {
  PeerCertificate._(this.certificatePem, this.privateKeyPem);

  final String certificatePem;
  final String privateKeyPem;

  factory PeerCertificate.generate({DateTime? now}) {
    final pair = generateKeyPair();
    final publicKey = encodePublicKey(pair.publicKey);
    final scalar = scalarToBytes(pair.privateKey.d!);
    final time = (now ?? DateTime.now()).toUtc();

    final name = _sequence([
      _set([
        _sequence([_oid(_oidCommonName), _utf8String('p2pchat peer')]),
      ]),
    ]);
    final tbs = _sequence([
      _explicit(0, _integer([2])),
      _integer(_serialNumber()),
      _sequence([_oid(_oidEcdsaWithSha256)]),
      name,
      _sequence([
        _asn1Time(time.subtract(const Duration(days: 1))),
        _asn1Time(time.add(const Duration(days: 365))),
      ]),
      name,
      _sequence([
        _sequence([_oid(_oidEcPublicKey), _oid(_oidPrime256v1)]),
        _bitString(publicKey),
      ]),
    ]);

    final signature = signMessage(key: pair.privateKey, message: tbs);
    final certificate = _sequence([
      tbs,
      _sequence([_oid(_oidEcdsaWithSha256)]),
      _bitString(
        _sequence([
          _integer(signature.sublist(0, scalarLength)),
          _integer(signature.sublist(scalarLength)),
        ]),
      ),
    ]);

    final privateKey = _sequence([
      _integer([1]),
      _tlv(0x04, scalar),
      _explicit(0, _oid(_oidPrime256v1)),
      _explicit(1, _bitString(publicKey)),
    ]);

    return PeerCertificate._(
      _pem('CERTIFICATE', certificate),
      _pem('EC PRIVATE KEY', privateKey),
    );
  }

  SecurityContext serverContext() => SecurityContext(withTrustedRoots: false)
    ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3
    ..useCertificateChainBytes(utf8.encode(certificatePem))
    ..usePrivateKeyBytes(utf8.encode(privateKeyPem));
}

Future<SecureServerSocket> listenForPeers({
  required Object address,
  required int port,
  PeerCertificate? certificate,
}) {
  final context = (certificate ?? PeerCertificate.generate()).serverContext();
  return SecureServerSocket.bind(address, port, context);
}

Future<SecureSocket> dialPeer({
  required Object host,
  required int port,
  Duration timeout = const Duration(seconds: 10),
}) {
  final context = SecurityContext(withTrustedRoots: false)
    ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3;
  return SecureSocket.connect(
    host,
    port,
    context: context,
    onBadCertificate: (_) => true,
    timeout: timeout,
  );
}

class FrameConnection {
  FrameConnection(this._socket) : _reader = FrameReader(_socket);

  final Socket _socket;
  final FrameReader _reader;

  Future<void> send(FrameType type, List<int> payload) async {
    _socket.add(encodeFrame(type, payload));
    await _socket.flush();
  }

  Future<Frame?> next() async {
    try {
      return await _reader.next();
    } on ProtocolException {
      await close();
      rethrow;
    }
  }

  Future<void> close() async {
    await _reader.cancel();
    await _socket.close();
    _socket.destroy();
  }
}

const _oidCommonName = [2, 5, 4, 3];
const _oidEcPublicKey = [1, 2, 840, 10045, 2, 1];
const _oidPrime256v1 = [1, 2, 840, 10045, 3, 1, 7];
const _oidEcdsaWithSha256 = [1, 2, 840, 10045, 4, 3, 2];

Uint8List _tlv(int tag, List<int> value) {
  final length = value.length;
  final List<int> encodedLength;
  if (length < 0x80) {
    encodedLength = [length];
  } else {
    final bytes = <int>[];
    for (var rest = length; rest > 0; rest >>= 8) {
      bytes.insert(0, rest & 0xff);
    }
    encodedLength = [0x80 | bytes.length, ...bytes];
  }
  return Uint8List.fromList([tag, ...encodedLength, ...value]);
}

Uint8List _sequence(List<List<int>> items) =>
    _tlv(0x30, [for (final item in items) ...item]);

Uint8List _set(List<List<int>> items) =>
    _tlv(0x31, [for (final item in items) ...item]);

Uint8List _explicit(int number, List<int> inner) => _tlv(0xa0 | number, inner);

Uint8List _integer(List<int> unsigned) {
  var start = 0;
  while (start < unsigned.length - 1 && unsigned[start] == 0) {
    start++;
  }
  final digits = unsigned.sublist(start);
  return _tlv(0x02, digits[0] >= 0x80 ? [0, ...digits] : digits);
}

Uint8List _bitString(List<int> bytes) => _tlv(0x03, [0, ...bytes]);

Uint8List _utf8String(String text) => _tlv(0x0c, utf8.encode(text));

// RFC 5280 asks for UTCTime through 2049 and GeneralizedTime from 2050 on.
Uint8List _asn1Time(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  final rest = '${two(time.month)}${two(time.day)}'
      '${two(time.hour)}${two(time.minute)}${two(time.second)}Z';
  if (time.year < 2050) {
    return _tlv(0x17, ascii.encode('${two(time.year % 100)}$rest'));
  }
  return _tlv(0x18, ascii.encode('${time.year}$rest'));
}

Uint8List _oid(List<int> arcs) {
  final out = <int>[arcs[0] * 40 + arcs[1]];
  for (final arc in arcs.skip(2)) {
    final groups = <int>[arc & 0x7f];
    for (var rest = arc >> 7; rest > 0; rest >>= 7) {
      groups.insert(0, 0x80 | (rest & 0x7f));
    }
    out.addAll(groups);
  }
  return _tlv(0x06, out);
}

Uint8List _serialNumber() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[0] &= 0x7f;
  bytes[0] |= 0x01;
  return Uint8List.fromList(bytes);
}

String _pem(String label, List<int> der) {
  final body = base64.encode(der);
  final lines = StringBuffer('-----BEGIN $label-----\n');
  for (var i = 0; i < body.length; i += 64) {
    lines.writeln(body.substring(i, min(i + 64, body.length)));
  }
  lines.write('-----END $label-----\n');
  return lines.toString();
}
