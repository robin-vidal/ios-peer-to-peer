import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:p2pchat/data/local_store.dart';
import 'package:p2pchat/data/model/chat_message_model.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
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

  final LocalStore _localStore = LocalStore();
  late final Outbox outbox;

  late final OutboxFlusher _outboxFlusher;

  RegistryClient? _client;

  RegistryClient? get client => _client;
  bool get isConnected => _client != null;

  final Map<Contact, ConversationLedger> _contactConversation = {};
  List<Contact> contacts = [];

  Future<void> _fetchContacts() async {
    contacts = (await Contact.getContacts()).toList();
  }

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
      final dir = await getApplicationSupportDirectory();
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

        final ledgerStore = await _localStore.openLedgerStore(
          Directory(join(dir.path, 'ledger')),
        );
        final outboxStore = await _localStore.openOutboxStore(
          Directory(dir.path),
        );
        outbox = await Outbox.open(store: outboxStore);

        _outboxFlusher = OutboxFlusher(
          outbox: outbox,
          isReachable: (contactId) async {
            final session = _sessionTable[contactId];

            return session != null && !session.isClosed;
          },
          send: (contactId, entries) async {
            final contact = await Contact.getContactById(contactId);
            if (contact == null) {
              return;
            }

            final session = _sessionTable[contactId]!;

            for (var entry in entries) {
              final message = await composeMessage(
                author: appIdentity,
                recipient: contact.contactCard,
                seq: 1,
                body: entry.payload,
              );
              session.send(FrameType.message, message.payload);
            }
          },
        );

        _peerListener = await PeerListener.bind(
          address: clientAddress.host,
          port: clientAddress.port,
          sessions: _sessionTable,
          handshake: listenerHandshake(
            identity: appIdentity,
            lookupContact: _lookupContactCallback,
          ),
          onSession: (session) async {
            final contact = await Contact.getContactById(session.contactId);
            if (contact != null) {
              final ledger = await ConversationLedger.open(
                self: appIdentity,
                contact: contact.contactCard,
                store: ledgerStore,
              );
              _contactConversation[contact] = ledger;
              session.frames.listen((event) async {
                if (event.type == FrameType.message) {
                  final results = await ledger.receive(event.payload);
                  for (var message in results.delivered) {
                    ChatMessageModel.addMessages(
                      message.conversationId,
                      message.body.toString(),
                      false,
                      message.timestamp,
                    );
                    final ackPayload = await ledger.acknowledge(message);
                    session.send(FrameType.ack, ackPayload.payload);
                  }
                } else if (event.type == FrameType.ack) {
                  if (await ledger.receiveAck(event.payload)) {
                    final ackMessage = openAck(
                      author: appIdentity,
                      acker: contact.contactCard,
                      payload: event.payload,
                    );
                    ChatMessageModel.ackMessage(
                      ackMessage.conversationId,
                      ackMessage.msgId,
                    );
                  }
                }
              });
              notifyListeners();
            }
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

      await refreshContact();

      notifyListeners();
    }
  }

  ConversationLedger? conversationOf(Contact contact) {
    return _contactConversation[contact];
  }

  PeerSession? sessionOf(Contact contact) {
    return _sessionTable[contact.id];
  }

  Future<void> refreshContact() async {
    await _fetchContacts();
    for (var contact in contacts) {
      if (_sessionTable[contact.id] == null) {
        _peerDialer.connect(contact.id);
      }
    }

    notifyListeners();
  }

  void close() {
    _peerListener.close();
    _outboxFlusher.pause();
    outbox.close();
    _client!.close();
  }
}
