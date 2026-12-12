import 'dart:async';
import 'dart:typed_data';

import 'chat_message.dart' show rawId;
import 'codec.dart';
import 'contact_card.dart';
import 'crypto.dart';
import 'exceptions.dart';
import 'frame.dart';
import 'identity.dart';
import 'peer_session.dart';
import 'peer_tls.dart';
import 'session_handshake.dart';

/// Finds the contact card of a contact id, or null for an unknown contact.
typedef ContactLookup = FutureOr<ContactCard?> Function(String contactId);

/// The dialer side of the handshake in session.md. Any failure throws, and
/// the dialer closes the connection without a reply.
DialerHandshake dialerHandshake({
  required Identity identity,
  required ContactLookup lookupContact,
}) {
  return (connection, contactId) async {
    final card = await _knownCard(lookupContact, contactId);
    final dialerId = rawId(identity.id);
    final listenerId = rawId(contactId);

    final ephemeral = generateKeyPair();
    final dialerEphemeral = encodePublicKey(ephemeral.publicKey);
    HandshakeSecrets? secrets;
    try {
      final helloSignature = await identity.sign(
        helloSigned(
          dialerId: dialerId,
          listenerId: listenerId,
          dialerEphemeral: dialerEphemeral,
        ),
      );
      await connection.send(
        FrameType.handshake,
        HandshakeHello(
          dialerId: dialerId,
          ephemeral: dialerEphemeral,
          signature: helloSignature,
        ).encode(),
      );

      final reply = HandshakeReply.decode(await _nextStep(connection));
      final listenerEphemeral = acceptEphemeral(
        reply.ephemeral,
        forbidden: [dialerEphemeral, ..._longTermKeys(identity, card)],
      );
      _verify(
        card,
        replySigned(
          dialerId: dialerId,
          listenerId: listenerId,
          dialerEphemeral: dialerEphemeral,
          listenerEphemeral: reply.ephemeral,
        ),
        reply.signature,
      );

      secrets = deriveHandshakeSecrets(
        ownEphemeral: ephemeral.privateKey,
        peerEphemeral: listenerEphemeral,
        dialerId: dialerId,
        listenerId: listenerId,
        dialerEphemeral: dialerEphemeral,
        listenerEphemeral: reply.ephemeral,
      );
      if (!constantTimeEquals(reply.confirmation, secrets.confirmListener)) {
        throw const ProtocolException('the listener confirmation is wrong');
      }

      await connection.send(
        FrameType.handshake,
        HandshakeConfirm(secrets.confirmDialer).encode(),
      );
      return secrets.keysForDialer();
    } finally {
      secrets?.wipe();
    }
  };
}

/// The listener side of the handshake in session.md. The dialer is admitted
/// only once its signature verifies, and the session keys are returned only
/// once its confirmation matches. Any failure throws, and the listener closes
/// the connection without a reply.
ListenerHandshake listenerHandshake({
  required Identity identity,
  required ContactLookup lookupContact,
}) {
  return (connection, admit) async {
    final hello = HandshakeHello.decode(await _nextStep(connection));
    final contactId = hexEncode(hello.dialerId);
    final card = await _knownCard(lookupContact, contactId);
    final listenerId = rawId(identity.id);

    final longTermKeys = _longTermKeys(identity, card);
    final dialerEphemeral =
        acceptEphemeral(hello.ephemeral, forbidden: longTermKeys);
    _verify(
      card,
      helloSigned(
        dialerId: hello.dialerId,
        listenerId: listenerId,
        dialerEphemeral: hello.ephemeral,
      ),
      hello.signature,
    );
    if (!admit(contactId)) {
      throw const ProtocolException('the dialer was not admitted');
    }

    final ephemeral = generateKeyPair();
    final listenerEphemeral = encodePublicKey(ephemeral.publicKey);
    acceptEphemeral(hello.ephemeral, forbidden: [listenerEphemeral]);
    HandshakeSecrets? secrets;
    try {
      secrets = deriveHandshakeSecrets(
        ownEphemeral: ephemeral.privateKey,
        peerEphemeral: dialerEphemeral,
        dialerId: hello.dialerId,
        listenerId: listenerId,
        dialerEphemeral: hello.ephemeral,
        listenerEphemeral: listenerEphemeral,
      );
      final replySignature = await identity.sign(
        replySigned(
          dialerId: hello.dialerId,
          listenerId: listenerId,
          dialerEphemeral: hello.ephemeral,
          listenerEphemeral: listenerEphemeral,
        ),
      );
      await connection.send(
        FrameType.handshake,
        HandshakeReply(
          ephemeral: listenerEphemeral,
          signature: replySignature,
          confirmation: secrets.confirmListener,
        ).encode(),
      );

      final confirm = HandshakeConfirm.decode(await _nextStep(connection));
      if (!constantTimeEquals(confirm.confirmation, secrets.confirmDialer)) {
        throw const ProtocolException('the dialer confirmation is wrong');
      }
      return (contactId, secrets.keysForListener());
    } finally {
      secrets?.wipe();
    }
  };
}

Future<ContactCard> _knownCard(ContactLookup lookup, String contactId) async {
  final card = await lookup(contactId);
  if (card == null) {
    throw const ProtocolException('the peer is not a known contact');
  }
  final derived = await Identity.deriveId(
    signingPublicKey: card.signingPublicKey,
    agreementPublicKey: card.agreementPublicKey,
  );
  if (!constantTimeEquals(rawId(derived), rawId(contactId))) {
    throw const ProtocolException('the contact card does not match its id');
  }
  return card;
}

List<Uint8List> _longTermKeys(Identity identity, ContactCard card) => [
      identity.signingPublicKey,
      identity.agreementPublicKey,
      card.signingPublicKey,
      card.agreementPublicKey,
    ];

void _verify(ContactCard card, Uint8List signed, Uint8List signature) {
  final valid = verifyMessage(
    key: decodePublicKey(card.signingPublicKey),
    message: signed,
    signature: signature,
  );
  if (!valid) {
    throw const ProtocolException('the peer signature does not verify');
  }
}

Future<Uint8List> _nextStep(FrameConnection connection) async {
  final frame = await connection.next();
  if (frame == null) {
    throw const ProtocolException('the peer closed during the handshake');
  }
  if (frame.type != FrameType.handshake) {
    throw const ProtocolException('a frame arrived before the handshake ended');
  }
  return frame.payload;
}
