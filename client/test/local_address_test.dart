import 'dart:io';

import 'package:registry_client/registry_client.dart';
import 'package:test/test.dart';

InternetAddress ip(String text) => InternetAddress(text);

void main() {
  test('a private IPv4 address is preferred', () {
    final chosen = pickLocalAddress([
      ip('fd12:3456::1'),
      ip('203.0.113.7'),
      ip('192.168.1.20'),
    ]);
    expect(chosen!.address, '192.168.1.20');
  });

  test('every private IPv4 range is recognised', () {
    for (final text in ['10.0.0.5', '172.16.0.5', '172.31.255.5']) {
      expect(
        pickLocalAddress([ip('203.0.113.7'), ip(text)])!.address,
        text,
      );
    }
    expect(
      pickLocalAddress([ip('172.32.0.5'), ip('203.0.113.7')])!.address,
      '172.32.0.5',
    );
  });

  test('another IPv4 address comes before IPv6', () {
    final chosen = pickLocalAddress([ip('fd12::1'), ip('203.0.113.7')]);
    expect(chosen!.address, '203.0.113.7');
  });

  test('a unique local IPv6 address comes before a global one', () {
    final chosen = pickLocalAddress([ip('2001:db8::1'), ip('fd12::1')]);
    expect(chosen!.address, 'fd12::1');
  });

  test('loopback, link local and unspecified addresses are never chosen', () {
    expect(
      pickLocalAddress([
        ip('127.0.0.1'),
        ip('::1'),
        ip('169.254.1.1'),
        ip('fe80::1'),
        ip('0.0.0.0'),
        ip('::'),
      ]),
      isNull,
    );
  });

  test('the published address is the chosen interface and the listen port',
      () async {
    final address = await localPeerAddress(
      port: 40123,
      candidates: () async => [ip('127.0.0.1'), ip('192.168.1.20')],
    );
    expect(address, const PeerAddress(host: '192.168.1.20', port: 40123));
  });

  test('no usable interface is an explicit error', () {
    expect(
      localPeerAddress(port: 40123, candidates: () async => [ip('127.0.0.1')]),
      throwsA(isA<NoLocalAddressException>()),
    );
  });

  test('an invalid port is refused', () {
    expect(
      localPeerAddress(
        port: 0,
        candidates: () async => [ip('192.168.1.20')],
      ),
      throwsA(isA<ProtocolException>()),
    );
  });
}
