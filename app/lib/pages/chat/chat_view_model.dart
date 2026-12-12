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

  RegistryClient? _client;

  RegistryClient? get client => _client;
  bool get isConnected => _client != null;

  Future<void> connect() async {
    if (!isConnected) {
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

  Future<Map<Contact, SignedPeerAddress?>?> publishAndFetchAddresses(
    List<Contact> contacts,
    PeerAddress clientAddress,
  ) async {
    final Map<Contact, SignedPeerAddress?> result = {};
    if (isConnected) {
      for (var contact in contacts) {
        await _client!.publishAddress(
          to: contact.contactCard,
          address: clientAddress,
        );
        result[contact] = await _client!.fetchAddress(of: contact.contactCard);
      }

      return result;
    }
    return null;
  }
}
