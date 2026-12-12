import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:registry_client/registry_client.dart';

class ChatViewModel extends ChangeNotifier {
  new({
    required this.registryHost,
    required this.registryPort,
    required this.pinnedSha256,
    required this.appIdentity,
  });

  final String registryHost;
  final int registryPort;
  final String pinnedSha256;
  final Identity appIdentity;

  late final PeerAddress clientAddress;

  late final PeerListener _peerListener;
  late final PeerDialer _peerDialer;
  final SessionTable _sessionTable = SessionTable();

  RegistryClient? _client;

  RegistryClient? get client => _client;
  bool get isConnected => _client != null;

  Future<int> findUnusedPort() async {
    final socket = await RawServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();

    return port;
  }

  Future<ContactCard?> _lookupContactCallback(String contactId) async {
    return (await Contact.getContactById(contactId))?.contactCard;
  }

  Future<void> connect() async {
    if (!isConnected) {
      clientAddress = await localPeerAddress(port: await findUnusedPort());
      try {
        if (_client != null) {
          await _client!.close();
        }

        _client = await RegistryClient.connect(
          host: registryHost,
          port: registryPort,
          pinnedSha256: pinnedSha256,
          identity: appIdentity,
        );

        _peerListener = await PeerListener.bind(
          address: clientAddress.host,
          port: clientAddress.port,
          sessions: _sessionTable,
          handshake: listenerHandshake(
            identity: appIdentity,
            lookupContact: _lookupContactCallback,
          ),
          onSession: (_) {
            notifyListeners();
          },
        );

        _peerDialer = PeerDialer(
          sessions: _sessionTable,
          handshake: dialerHandshake(
            identity: appIdentity,
            lookupContact: _lookupContactCallback,
          ),
          lookup: (contactId) async {
            final contact = await Contact.getContactById(contactId);
            if (contact != null) {
              final signedPeerAddress = await _client!.fetchAddress(
                of: contact.contactCard,
              );
              return signedPeerAddress?.address;
            }

            return null;
          },
        );
      } on Exception {
        _client = null;
      }
      notifyListeners();
    }
  }

  FutureOr<void> publishAddresses(List<Contact> contacts) async {
    List<Future<void>> futures = [];
    if (isConnected) {
      for (var contact in contacts) {
        futures.add(
          _client!.publishAddress(
            to: contact.contactCard,
            address: clientAddress,
          ),
        );
      }

      await Future.wait(futures);
      notifyListeners();
    }
  }

  PeerSession? sessionOf(Contact contact) {
    return _sessionTable[contact.id];
  }
}
