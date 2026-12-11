import 'dart:io';

import 'exceptions.dart';
import 'peer_address.dart';

Future<PeerAddress> localPeerAddress({
  required int port,
  Future<List<InternetAddress>> Function()? candidates,
}) async {
  final addresses = await (candidates ?? _interfaceAddresses)();
  final chosen = pickLocalAddress(addresses);
  if (chosen == null) {
    throw const NoLocalAddressException(
      'no local network address to publish, join a network first',
    );
  }
  final address = PeerAddress(host: chosen.address, port: port);
  address.validate();
  return address;
}

InternetAddress? pickLocalAddress(Iterable<InternetAddress> addresses) {
  final usable = addresses
      .where((a) => !a.isLoopback && !a.isLinkLocal && !a.isMulticast)
      .toList();
  for (final rank in [_privateIPv4, _otherIPv4, _uniqueLocalIPv6, _anyIPv6]) {
    for (final address in usable) {
      if (rank(address)) {
        return address;
      }
    }
  }
  return null;
}

Future<List<InternetAddress>> _interfaceAddresses() async {
  final interfaces = await NetworkInterface.list(
    includeLoopback: false,
    includeLinkLocal: false,
  );
  return [for (final interface in interfaces) ...interface.addresses];
}

bool _privateIPv4(InternetAddress address) {
  if (address.type != InternetAddressType.IPv4) {
    return false;
  }
  final b = address.rawAddress;
  return b[0] == 10 ||
      (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
      (b[0] == 192 && b[1] == 168);
}

bool _otherIPv4(InternetAddress address) =>
    address.type == InternetAddressType.IPv4 && !_isUnspecified(address);

bool _uniqueLocalIPv6(InternetAddress address) =>
    address.type == InternetAddressType.IPv6 &&
    (address.rawAddress[0] & 0xfe) == 0xfc;

bool _anyIPv6(InternetAddress address) =>
    address.type == InternetAddressType.IPv6 && !_isUnspecified(address);

bool _isUnspecified(InternetAddress address) =>
    address.rawAddress.every((b) => b == 0);
    