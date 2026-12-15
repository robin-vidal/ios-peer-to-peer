import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:p2pchat/app_identity.dart';
import 'package:p2pchat/data/local_store.dart';
import 'package:p2pchat/data/model/chat_message_model.dart';
import 'package:p2pchat/data/model/contact.dart';
import 'package:p2pchat/utils.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:registry_client/registry_client.dart';

const registryHost = String.fromEnvironment("REGISTRY_HOST");
const registryPort = int.fromEnvironment("REGISTRY_PORT");
const pinnedSha256 = String.fromEnvironment("REGISTRY_PINNED_CERIFICAT");

typedef NewMessageListner = void Function(
  Uint8List conversationId,
  Uint8List messageId,
);

typedef AckListener = void Function(Uint8List conversationId, Uint8List msgId);
typedef SessionChangeListener = void Function();

class ClientRegistryManager {
  ClientRegistryManager._({
    required this._peerListener,
    required this._peerDialer,
    required this._outbox,
    required this._outboxFlusher,
    required this._client,
    required this._sessionTable,
    required this._ledgerFor,
    required this._ledgers,
    required this._publishTo,
  });

  static ClientRegistryManager? _instance;
  static final List<NewMessageListner> _newMessageListeners = [];
  static final List<AckListener> _ackListeners = [];
  static final List<SessionChangeListener> _sessionListeners = [];

  final RegistryClient _client;
  final PeerListener _peerListener;
  final PeerDialer _peerDialer;
  final SessionTable _sessionTable;

  final Outbox _outbox;
  final OutboxFlusher _outboxFlusher;

  final Map<String, ConversationLedger> _ledgers;
  final Future<ConversationLedger> Function(Contact contact) _ledgerFor;
  final Future<void> Function(Contact contact) _publishTo;
  final Map<String, DateTime> _lastPublished = {};

  static Future<ContactCard?> _lookupContactCallback(String contactId) async {
    return (await Contact.getContactById(contactId))?.contactCard;
  }

  static Future<RegistryClient> _connectUntilSuccess(
    Identity appIdentity,
  ) async {
    while (true) {
      try {
        return await RegistryClient.connect(
          host: registryHost,
          port: registryPort,
          pinnedSha256: pinnedSha256,
          identity: appIdentity,
        );
      } on Exception {
        /**An error occured while try to connect to the client. */
      }
    }
  }

  static Future<void> _setupInstance() async {
    final appIdentity = await getAppIdentity();
    final clientAddress = await localPeerAddress(port: await findUnusedPort());
    final dir = await getApplicationSupportDirectory();

    final sessionTable = SessionTable();
    final localStore = LocalStore();

    final client = await _connectUntilSuccess(appIdentity!);

    final ledgerStore = await localStore.openLedgerStore(
      Directory(join(dir.path, 'ledger')),
    );
    final outboxStore = await localStore.openOutboxStore(Directory(dir.path));
    final outbox = await Outbox.open(store: outboxStore);

    final outboxFlusher = OutboxFlusher(
      outbox: outbox,
      isReachable: (contactId) async {
        final session = sessionTable[contactId];

        return session != null && !session.isClosed;
      },
      send: (contactId, entries) async {
        final session = sessionTable[contactId];
        if (session == null || session.isClosed) {
          return;
        }

        for (var entry in entries) {
          await session.send(FrameType.message, entry.payload);
        }
      },
    );

    // The registry speaks one request at a time on one connection: two
    // overlapping requests would mix up their replies.
    var registryQueue = Future<void>.value();
    Future<T> serialized<T>(Future<T> Function() request) {
      final result = registryQueue.then((_) => request());
      registryQueue = result.then((_) {}, onError: (Object _) {});
      return result;
    }

    // One ledger per contact, keyed by id: a Contact is a new object each
    // time it is read from the database.
    final Map<String, ConversationLedger> ledgers = {};
    final Map<String, Future<ConversationLedger>> openingLedgers = {};
    Future<ConversationLedger> ledgerFor(Contact contact) {
      final open = ledgers[contact.id];
      if (open != null) {
        return Future.value(open);
      }
      final opening = openingLedgers[contact.id];
      if (opening != null) {
        return opening;
      }
      final future = ConversationLedger.open(
        self: appIdentity,
        contact: contact.contactCard,
        store: ledgerStore,
      ).then((ledger) {
        ledgers[contact.id] = ledger;
        return ledger;
      });
      openingLedgers[contact.id] = future;
      unawaited(
        future.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
          unawaited(openingLedgers.remove(contact.id));
        }),
      );
      return future;
    }

    // Every session, accepted or dialed, gets its frames read exactly once.
    final Set<PeerSession> attached = {};
    Future<void> attachSession(PeerSession session) async {
      if (!attached.add(session)) {
        return;
      }
      final contact = await Contact.getContactById(session.contactId);
      if (contact == null) {
        await session.close();
        return;
      }
      final ledger = await ledgerFor(contact);

      session.frames.listen(
        (event) async {
          try {
            if (event.type == FrameType.message) {
              final results = await ledger.receive(event.payload);
              for (var message in results.delivered) {
                await ChatMessageModel.addMessages(
                  message.msgId,
                  message.conversationId,
                  message.text,
                  false,
                  message.timestamp,
                );
                final ackPayload = await ledger.acknowledge(message);
                await session.send(FrameType.ack, ackPayload.payload);
                for (var listener in _newMessageListeners) {
                  listener(message.conversationId, message.msgId);
                }
              }
            } else if (event.type == FrameType.ack) {
              if (await ledger.receiveAck(event.payload)) {
                final ackMessage = openAck(
                  author: appIdentity,
                  acker: contact.contactCard,
                  payload: event.payload,
                );
                await outbox.markDelivered(ackMessage.msgId);
                await ChatMessageModel.ackMessage(
                  ackMessage.conversationId,
                  ackMessage.msgId,
                );
                for (var listener in _ackListeners) {
                  listener(ackMessage.conversationId, ackMessage.msgId);
                }
              }
            }
          } on Exception {
            /* A bad frame is dropped; the session stays up. */
          }
        },
        onDone: () => attached.remove(session),
      );

      outboxFlusher.contactReachable(contact.id);
      for (var listener in _sessionListeners) {
        listener();
      }
    }

    final peerListener = await PeerListener.bind(
      address: clientAddress.host,
      port: clientAddress.port,
      sessions: sessionTable,
      handshake: listenerHandshake(
        identity: appIdentity,
        lookupContact: _lookupContactCallback,
      ),
      onSession: (session) => unawaited(attachSession(session)),
    );

    final peerDialer = PeerDialer(
      sessions: sessionTable,
      handshake: dialerHandshake(
        identity: appIdentity,
        lookupContact: _lookupContactCallback,
      ),
      lookup: (contactId) async {
        final contact = await Contact.getContactById(contactId);
        if (contact != null) {
          try {
            final signedPeerAddress = await serialized(
              () => client.fetchAddress(of: contact.contactCard),
            );
            return signedPeerAddress?.address;
          } on Exception {
            return null;
          }
        }

        return null;
      },
    );

    _instance = ClientRegistryManager._(
      peerListener: peerListener,
      peerDialer: peerDialer,
      outbox: outbox,
      outboxFlusher: outboxFlusher,
      client: client,
      sessionTable: sessionTable,
      ledgerFor: ledgerFor,
      ledgers: ledgers,
      publishTo: (contact) => serialized(
        () => client.publishAddress(
          to: contact.contactCard,
          address: clientAddress,
        ),
      ),
    );
    _instance!._attachSession = attachSession;

    unawaited(Future.doWhile(_tryConnectAllContacts));
  }

  static Future<ClientRegistryManager> get instance async {
    if (_instance == null) {
      await _setupInstance();
    }

    return _instance!;
  }

  Future<void> Function(PeerSession session)? _attachSession;

  ConversationLedger? conversationOf(Contact contact) {
    return _ledgers[contact.id];
  }

  PeerSession? sessionOf(Contact contact) {
    return _sessionTable[contact.id];
  }

  static Future<bool> _tryConnectAllContacts() async {
    if (_instance == null) {
      return false;
    }

    final contacts = await Contact.getContacts();
    final connectionFutures = <Future<void>>[];

    try {
      await _instance!._publishToAll(contacts);

      for (var contact in contacts) {
        if (_instance!.sessionOf(contact) == null) {
          connectionFutures.add(
            _instance!._connectIgnoringUnreachable(contact.id),
          );
        }
      }

      await Future.wait(connectionFutures);

      for (var listener in _sessionListeners) {
        listener();
      }
    } on Object {
      /* Keep the loop alive: the next round retries. */
    }
    await Future<void>.delayed(const Duration(seconds: 10));
    return _instance != null;
  }

  // The registry drops a blob when the connection that published it closes,
  // and a contact refuses a blob older than 24 hours: publish to every
  // contact on start, to new contacts as they appear, and again every 20
  // minutes, which also keeps the registry connection under its 30-minute
  // idle limit.
  Future<void> _publishToAll(Iterable<Contact> contacts) async {
    final now = DateTime.now();
    for (var contact in contacts) {
      final last = _lastPublished[contact.id];
      if (last != null && now.difference(last) < const Duration(minutes: 20)) {
        continue;
      }
      try {
        await _publishTo(contact);
        _lastPublished[contact.id] = now;
      } on Exception {
        /* Retried on the next round. */
      }
    }
  }

  Future<void> _connectIgnoringUnreachable(String contactId) async {
    try {
      final session = await _peerDialer.connect(contactId);
      await _attachSession?.call(session);
    } on Exception {
      /* No Session created. */
    }
  }

  void closeSession(Contact contact) async {
    final session = sessionOf(contact);

    await session?.close();
    _ledgers.remove(contact.id);
    _lastPublished.remove(contact.id);
  }

  Future<void> sendMessage(Contact recipient, String message) async {
    final ledger = await _ledgerFor(recipient);

    final outgoingMessage = await ledger.compose(utf8.encode(message));
    await _outbox.enqueue(
      contactId: recipient.id,
      msgId: outgoingMessage.msgId,
      payload: outgoingMessage.payload,
    );

    await ChatMessageModel.addMessages(
      outgoingMessage.msgId,
      outgoingMessage.conversationId,
      message,
      true,
      outgoingMessage.timestamp,
    );

    for (var listener in _newMessageListeners) {
      listener(outgoingMessage.conversationId, outgoingMessage.msgId);
    }

    _outboxFlusher.wake();
  }

  Future<void> close() async {
    _outboxFlusher.pause();
    await _outbox.close();
    await _peerListener.close();
    await _client.close();

    _instance = null;
  }

  static void addNewMessageListener(NewMessageListner listener) {
    _newMessageListeners.add(listener);
  }

  static void addAckListener(AckListener listener) {
    _ackListeners.add(listener);
  }

  static void addSessionChangeListener(SessionChangeListener listener) {
    _sessionListeners.add(listener);
  }

  static bool removeNewMessageListener(NewMessageListner listener) {
    return _newMessageListeners.remove(listener);
  }

  static bool removeAckListener(AckListener listener) {
    return _ackListeners.remove(listener);
  }

  static bool removeSessionChangeListener(SessionChangeListener listener) {
    return _sessionListeners.remove(listener);
  }
}
