import 'dart:async';
import 'dart:typed_data';

import 'package:registry_client/registry_client.dart';
import 'package:test/test.dart';

Uint8List header({
  int version = 0x01,
  int type = 0x02,
  int reserved = 0,
  required int length,
}) {
  final out = Uint8List(frameHeaderLength);
  ByteData.view(out.buffer)
    ..setUint8(0, version)
    ..setUint8(1, type)
    ..setUint16(2, reserved)
    ..setUint32(4, length);
  return out;
}

FrameReader readerOf(List<List<int>> chunks) =>
    FrameReader(Stream<List<int>>.fromIterable(chunks));

Uint8List bytes(int length) =>
    Uint8List.fromList(List<int>.generate(length, (i) => i & 0xff));

void main() {
  group('encode then read', () {
    test('every type round trips with its smallest and largest payload',
        () async {
      for (final type in FrameType.values) {
        for (final length in {type.minLength, type.maxLength}) {
          final payload = bytes(length);
          final frame = await readerOf([encodeFrame(type, payload)]).next();
          expect(frame!.type, type, reason: type.name);
          expect(frame.payload, payload, reason: type.name);
        }
      }
    });

    test('the header is version, type, two zero bytes, big endian length', () {
      final frame = encodeFrame(FrameType.ack, bytes(300));
      expect(frame.sublist(0, 8), [0x01, 0x03, 0, 0, 0, 0, 0x01, 0x2c]);
      expect(frame, hasLength(8 + 300));
    });

    test('a frame split byte by byte is still one frame', () async {
      final encoded = encodeFrame(FrameType.handshake, bytes(173));
      final reader = readerOf([
        for (final b in encoded) [b],
      ]);
      final frame = await reader.next();
      expect(frame!.payload, bytes(173));
      expect(await reader.next(), isNull);
    });

    test('two frames in one read are two frames', () async {
      final reader = readerOf([
        [
          ...encodeFrame(FrameType.keepalive, const []),
          ...encodeFrame(FrameType.message, bytes(92)),
        ],
      ]);
      expect((await reader.next())!.type, FrameType.keepalive);
      expect((await reader.next())!.type, FrameType.message);
      expect(await reader.next(), isNull);
    });

    test('the header getter gives the bytes that were sent', () {
      final encoded = encodeFrame(FrameType.message, bytes(100));
      final frame = Frame(FrameType.message, bytes(100));
      expect(frame.header, encoded.sublist(0, 8));
    });
  });

  group('the sender is bound by the same limits', () {
    test('a message over the cap is refused', () {
      expect(
        () => encodeFrame(FrameType.message, bytes(maxFramePayload + 1)),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('a keepalive with a payload is refused', () {
      expect(
        () => encodeFrame(FrameType.keepalive, [0]),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('an empty message is refused', () {
      expect(
        () => encodeFrame(FrameType.message, const []),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('truncated frames', () {
    test('a stream that ends inside the header is refused', () {
      expect(
        readerOf([
          [0x01, 0x02, 0, 0],
        ]).next(),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('a stream that ends inside the payload is refused', () {
      expect(
        readerOf([header(length: 100), bytes(99)]).next(),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('a stream that ends between two frames is a clean end', () async {
      expect(await readerOf(const []).next(), isNull);
    });
  });

  group('oversized and undersized lengths', () {
    test('an oversized length is refused before the payload is read', () async {
      final controller = StreamController<List<int>>();
      controller.add(header(length: 0xffffffff));
      final reader = FrameReader(controller.stream);
      await expectLater(
        reader.next().timeout(const Duration(seconds: 2)),
        throwsA(isA<ProtocolException>()),
      );
      await reader.cancel();
    });

    test('one byte over the cap of each type is refused', () {
      for (final type in FrameType.values) {
        expect(
          readerOf([header(type: type.code, length: type.maxLength + 1)])
              .next(),
          throwsA(isA<ProtocolException>()),
          reason: type.name,
        );
      }
    });

    test('one byte under the minimum of each type is refused', () {
      for (final type in FrameType.values.where((t) => t.minLength > 0)) {
        expect(
          readerOf([
            header(type: type.code, length: type.minLength - 1),
            bytes(type.minLength - 1),
          ]).next(),
          throwsA(isA<ProtocolException>()),
          reason: type.name,
        );
      }
    });
  });

  group('header refusals', () {
    test('a version other than 1 is refused', () {
      expect(
        readerOf([header(version: 2, length: 92), bytes(92)]).next(),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('non zero reserved bytes are refused', () {
      expect(
        readerOf([header(reserved: 1, length: 92), bytes(92)]).next(),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('type 0, the reserved types and unknown types are refused', () {
      for (final code in [0x00, 0x05, 0x06, 0x07, 0x08, 0xff]) {
        expect(
          readerOf([header(type: code, length: 0)]).next(),
          throwsA(isA<ProtocolException>()),
          reason: 'type $code',
        );
      }
    });

    test('a zero filled buffer is not a frame', () {
      expect(
        readerOf([Uint8List(64)]).next(),
        throwsA(isA<ProtocolException>()),
      );
    });
  });
}
