import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/client_registry_manager.dart';
import 'package:p2pchat/data/model/contact.dart';

class ChatViewModel extends ChangeNotifier {
  ClientRegistryManager? _client;

  bool get isConnected => _client != null;

  List<Contact> contacts = [];

  Future<void> _fetchContacts() async {
    contacts = (await Contact.getContacts()).toList();
  }

  Future<void> connect() async {
    if (!isConnected) {
      _client = await ClientRegistryManager.instance;
    }
  }

  Future<void> refreshContact() async {
    await _fetchContacts();

    notifyListeners();
  }

  void onPeersSessionChange() {
    notifyListeners();
  }

  bool isContactOnline(Contact contact) {
    if (_client != null) {
      return _client!.sessionOf(contact) != null;
    }

    return false;
  }
}
