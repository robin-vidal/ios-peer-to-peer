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

  RegistryClient? _client;

  Map<Contact, SignedPeerAddress?> _address = {};

  RegistryClient? get client => _client;
  bool get isConnected => _client != null;

  Future<int> findUnusedPort() async {
    final socket = await RawServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();

    return port;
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
      } on Exception {
        _client = null;
      }
      notifyListeners();
    }
  }

  FutureOr<void> publishAndFetchAddresses(List<Contact> contacts) async {
    List<Future<void>> futures = [];
    _address = {};
    if (isConnected) {
      for (var contact in contacts) {
        futures.add(
          _client!
              .publishAddress(to: contact.contactCard, address: clientAddress)
              .then(
                (_) {
                  client!
                      .fetchAddress(of: contact.contactCard)
                      .then(
                        (address) {
                          _address[contact] = address;
                        },
                        onError: (_) {
                          _address[contact] = null;
                        },
                      );
                },
                onError: (_) {
                  _address[contact] = null;
                },
              ),
        );
      }

      await Future.wait(futures);
      notifyListeners();
    }
  }

  SignedPeerAddress? addressOf(Contact contact) {
    return _address[contact];
  }
}
