import 'dart:async';
import 'dart:io';

import 'package:registry_client/registry_client.dart';
import 'package:test/test.dart';

void main() {
  test('two peers exchange frames over TLS 1.3 with a generated certificate',
      () async {
    final server = await listenForPeers(
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
    addTearDown(server.close);

    final accepted = Completer<FrameConnection>();
    server.listen((socket) {
      if (!accepted.isCompleted) {
        accepted.complete(FrameConnection(socket));
      }
    });

    final socket = await dialPeer(
      host: InternetAddress.loopbackIPv4,
      port: server.port,
    );
    expect(socket.selectedProtocol, isNull);
    expect(socket.peerCertificate, isNotNull);

    final dialer = FrameConnection(socket);
    final listener = await accepted.future;
    addTearDown(dialer.close);
    addTearDown(listener.close);

    final payload = List<int>.generate(173, (i) => i);
    await dialer.send(FrameType.handshake, payload);
    final received = await listener.next();
    expect(received!.type, FrameType.handshake);
    expect(received.payload, payload);

    await listener.send(FrameType.keepalive, const []);
    expect((await dialer.next())!.type, FrameType.keepalive);
  });

  test('each listener gets its own certificate', () {
    final a = PeerCertificate.generate();
    final b = PeerCertificate.generate();
    expect(a.certificatePem, startsWith('-----BEGIN CERTIFICATE-----'));
    expect(a.privateKeyPem, startsWith('-----BEGIN EC PRIVATE KEY-----'));
    expect(a.certificatePem, isNot(b.certificatePem));
  });

  test('the peer closing between two frames ends the stream cleanly', () async {
    final server = await listenForPeers(
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
    addTearDown(server.close);

    final accepted = Completer<FrameConnection>();
    server.listen((socket) {
      if (!accepted.isCompleted) {
        accepted.complete(FrameConnection(socket));
      }
    });

    final dialer = FrameConnection(
      await dialPeer(host: InternetAddress.loopbackIPv4, port: server.port),
    );
    final listener = await accepted.future;
    addTearDown(listener.close);

    await dialer.send(FrameType.keepalive, const []);
    await dialer.close();

    expect((await listener.next())!.type, FrameType.keepalive);
    expect(await listener.next(), isNull);
  });

  test('a refused frame closes the connection', () async {
    final server = await listenForPeers(
      address: InternetAddress.loopbackIPv4,
      port: 0,
    );
    addTearDown(server.close);

    final accepted = Completer<FrameConnection>();
    server.listen((socket) {
      if (!accepted.isCompleted) {
        accepted.complete(FrameConnection(socket));
      }
    });

    final socket = await dialPeer(
      host: InternetAddress.loopbackIPv4,
      port: server.port,
    );
    final dialer = FrameConnection(socket);
    addTearDown(dialer.close);
    final listener = await accepted.future;

    socket.add([frameVersion + 1, 0x02, 0, 0, 0, 0, 0, 92]);
    socket.add(List<int>.filled(92, 0));
    await socket.flush();

    await expectLater(listener.next(), throwsA(isA<ProtocolException>()));
    expect(await dialer.next(), isNull);
  });
}
