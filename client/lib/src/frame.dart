import 'dart:async';
import 'dart:typed_data';

import 'package:async/async.dart';

import 'exceptions.dart';

const int frameVersion = 0x01;
const int frameHeaderLength = 8;
const int maxFramePayload = 65536;

enum FrameType {
  handshake(0x01, 36, 1024),
  message(0x02, 92, maxFramePayload),
  ack(0x03, 92, 1024),
  keepalive(0x04, 0, 0);

  const FrameType(this.code, this.minLength, this.maxLength);

  final int code;
  final int minLength;
  final int maxLength;

  static FrameType? fromCode(int code) {
    for (final type in values) {
      if (type.code == code) {
        return type;
      }
    }
    return null;
  }

  bool accepts(int length) => length >= minLength && length <= maxLength;
}

class Frame {
  Frame(this.type, this.payload, {Uint8List? header})
      : header = header ?? frameHeader(type, payload.length);

  final FrameType type;
  final Uint8List payload;

  // The bytes as they were read, since they are the additional authenticated
  // data of the seal in session.md.
  final Uint8List header;
}

Uint8List frameHeader(FrameType type, int length) {
  final header = Uint8List(frameHeaderLength);
  ByteData.view(header.buffer)
    ..setUint8(0, frameVersion)
    ..setUint8(1, type.code)
    ..setUint16(2, 0)
    ..setUint32(4, length);
  return header;
}

Uint8List encodeFrame(FrameType type, List<int> payload) {
  if (!type.accepts(payload.length)) {
    throw ProtocolException(
      'a ${type.name} frame cannot carry ${payload.length} bytes',
    );
  }
  final out = Uint8List(frameHeaderLength + payload.length)
    ..setRange(0, frameHeaderLength, frameHeader(type, payload.length))
    ..setRange(frameHeaderLength, frameHeaderLength + payload.length, payload);
  return out;
}

class FrameReader {
  FrameReader(Stream<List<int>> stream)
      : _reader = ChunkedStreamReader<int>(stream);

  final ChunkedStreamReader<int> _reader;

  Future<Frame?> next() async {
    final header = await _reader.readBytes(frameHeaderLength);
    if (header.isEmpty) {
      return null;
    }
    if (header.length < frameHeaderLength) {
      throw const ProtocolException('the stream ended inside a frame header');
    }

    final view = ByteData.sublistView(header);
    if (view.getUint8(0) != frameVersion) {
      throw const ProtocolException('unknown frame version');
    }
    final type = FrameType.fromCode(view.getUint8(1));
    if (type == null) {
      throw const ProtocolException('refused frame type');
    }
    if (view.getUint16(2) != 0) {
      throw const ProtocolException('reserved bytes are not zero');
    }
    final length = view.getUint32(4);
    if (!type.accepts(length)) {
      throw ProtocolException('a ${type.name} frame cannot be $length bytes');
    }

    final payload = await _reader.readBytes(length);
    if (payload.length < length) {
      throw const ProtocolException('the stream ended inside a frame payload');
    }
    return Frame(type, payload, header: header);
  }

  Future<void> cancel() => _reader.cancel();
}
