import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:registry_client/registry_client.dart';

// The two sides of a fake session must use complementary keys: whichever
// side sends under one key, the other must receive under the same key.
Uint8List _keyDialerToListener = Uint8List(32)..fillRange(0, 32, 0xaa);
Uint8List _keyListenerToDialer = Uint8List(32)..fillRange(0, 32, 0xbb);

SessionKeys fakeDialerSessionKeys() => SessionKeys(
      sendKey: Uint8List.fromList(_keyDialerToListener),
      receiveKey: Uint8List.fromList(_keyListenerToDialer),
      sessionId: Uint8List(16)..fillRange(0, 16, 0xcc),
    );

SessionKeys fakeListenerSessionKeys() => SessionKeys(
      sendKey: Uint8List.fromList(_keyListenerToDialer),
      receiveKey: Uint8List.fromList(_keyDialerToListener),
      sessionId: Uint8List(16)..fillRange(0, 16, 0xcc),
    );

List<int> _idPayload(String id) => utf8.encode(id.padRight(36));

String _idOf(Frame frame) => utf8.decode(frame.payload).trimRight();

DialerHandshake fakeDialerHandshake(String ownId) {
  return (connection, contactId) async {
    await connection.send(FrameType.handshake, _idPayload(ownId));
    final reply = await connection.next();
    if (reply == null || reply.type != FrameType.handshake) {
      throw const ProtocolException('the listener closed the handshake');
    }
    if (_idOf(reply) != contactId) {
      throw const ProtocolException('the listener is not the contact dialed');
    }
    return fakeDialerSessionKeys();
  };
}

ListenerHandshake fakeListenerHandshake(String ownId) {
  return (connection, admit) async {
    final hello = await connection.next();
    if (hello == null || hello.type != FrameType.handshake) {
      throw const ProtocolException('no hello');
    }
    final contactId = _idOf(hello);
    if (!admit(contactId)) {
      throw const ProtocolException('refused');
    }
    await connection.send(FrameType.handshake, _idPayload(ownId));
    return (contactId, fakeListenerSessionKeys());
  };
}

Future<(FrameConnection, FrameConnection, Future<void> Function())>
    connectedPair() async {
  final server = await listenForPeers(
    address: InternetAddress.loopbackIPv4,
    port: 0,
  );
  final accepted = Completer<FrameConnection>();
  server.listen((socket) => accepted.complete(FrameConnection(socket)));
  final dialer = FrameConnection(
    await dialPeer(host: InternetAddress.loopbackIPv4, port: server.port),
  );
  final listener = await accepted.future;
  Future<void> dispose() async {
    await dialer.close();
    await listener.close();
    await server.close();
  }

  return (dialer, listener, dispose);
}

class FakeClock {
  DateTime current = DateTime.utc(2026);
  Duration slept = Duration.zero;
  int sleeps = 0;

  DateTime now() => current;

  Future<void> sleep(Duration delay) async {
    current = current.add(delay);
    slept += delay;
    sleeps++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

Future<void> eventually(
  bool Function() condition, {
  Duration within = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(within);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('condition not met within $within');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
