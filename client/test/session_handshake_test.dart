import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart'
    show AsymmetricKeyPair, ECPrivateKey, ECPublicKey;
import 'package:registry_client/registry_client.dart';
import 'package:registry_client/src/codec.dart';
import 'package:registry_client/src/crypto.dart';
import 'package:registry_client/src/session_handshake.dart';
import 'package:test/test.dart';

void main() {
  final dialerId = Uint8List(32)..fillRange(0, 32, 0x11);
  final listenerId = Uint8List(32)..fillRange(0, 32, 0x22);

  HandshakeSecrets derive({
    required bool asDialer,
    required AsymmetricKeyPair<ECPublicKey, ECPrivateKey> dialer,
    required AsymmetricKeyPair<ECPublicKey, ECPrivateKey> listener,
  }) {
    final dialerEphemeral = encodePublicKey(dialer.publicKey);
    final listenerEphemeral = encodePublicKey(listener.publicKey);
    return deriveHandshakeSecrets(
      ownEphemeral: asDialer ? dialer.privateKey : listener.privateKey,
      peerEphemeral: asDialer ? listener.publicKey : dialer.publicKey,
      dialerId: dialerId,
      listenerId: listenerId,
      dialerEphemeral: dialerEphemeral,
      listenerEphemeral: listenerEphemeral,
    );
  }

  group('key schedule', () {
    test('both roles derive the same secrets', () {
      final dialer = generateKeyPair();
      final listener = generateKeyPair();

      final ofDialer =
          derive(asDialer: true, dialer: dialer, listener: listener);
      final ofListener =
          derive(asDialer: false, dialer: dialer, listener: listener);

      expect(ofDialer.dialerToListener, ofListener.dialerToListener);
      expect(ofDialer.listenerToDialer, ofListener.listenerToDialer);
      expect(ofDialer.confirmDialer, ofListener.confirmDialer);
      expect(ofDialer.confirmListener, ofListener.confirmListener);
      expect(ofDialer.sessionId, ofListener.sessionId);
    });

    test('derives keys of the lengths session.md names', () {
      final secrets = derive(
        asDialer: true,
        dialer: generateKeyPair(),
        listener: generateKeyPair(),
      );

      expect(secrets.dialerToListener, hasLength(32));
      expect(secrets.listenerToDialer, hasLength(32));
      expect(secrets.confirmDialer, hasLength(32));
      expect(secrets.confirmListener, hasLength(32));
      expect(secrets.sessionId, hasLength(16));
    });

    test('every derived value is distinct', () {
      final secrets = derive(
        asDialer: true,
        dialer: generateKeyPair(),
        listener: generateKeyPair(),
      );
      final values = [
        secrets.dialerToListener,
        secrets.listenerToDialer,
        secrets.confirmDialer,
        secrets.confirmListener,
      ].map(base64.encode).toSet();

      expect(values, hasLength(4));
    });

    test('the send key of one side is the receive key of the other', () {
      final dialer = generateKeyPair();
      final listener = generateKeyPair();
      final dialerKeys =
          derive(asDialer: true, dialer: dialer, listener: listener)
              .keysForDialer();
      final listenerKeys =
          derive(asDialer: false, dialer: dialer, listener: listener)
              .keysForListener();

      expect(dialerKeys.sendKey, listenerKeys.receiveKey);
      expect(dialerKeys.receiveKey, listenerKeys.sendKey);
      expect(dialerKeys.sessionId, listenerKeys.sessionId);
    });

    test('a new ephemeral gives new keys', () {
      final dialer = generateKeyPair();
      final first = derive(
        asDialer: true,
        dialer: dialer,
        listener: generateKeyPair(),
      );
      final second = derive(
        asDialer: true,
        dialer: dialer,
        listener: generateKeyPair(),
      );

      expect(first.dialerToListener, isNot(second.dialerToListener));
      expect(first.confirmDialer, isNot(second.confirmDialer));
    });

    test('the identities are bound into the keys', () {
      final dialer = generateKeyPair();
      final listener = generateKeyPair();
      final secrets =
          derive(asDialer: true, dialer: dialer, listener: listener);
      final otherPair = deriveHandshakeSecrets(
        ownEphemeral: dialer.privateKey,
        peerEphemeral: listener.publicKey,
        dialerId: dialerId,
        listenerId: Uint8List(32)..fillRange(0, 32, 0x33),
        dialerEphemeral: encodePublicKey(dialer.publicKey),
        listenerEphemeral: encodePublicKey(listener.publicKey),
      );

      expect(secrets.dialerToListener, isNot(otherPair.dialerToListener));
    });

    test('wiping zeroes every derived value', () {
      final secrets = derive(
        asDialer: true,
        dialer: generateKeyPair(),
        listener: generateKeyPair(),
      );
      final keys = secrets.keysForDialer();
      secrets.wipe();
      keys.wipe();

      for (final bytes in [
        secrets.dialerToListener,
        secrets.listenerToDialer,
        secrets.confirmDialer,
        secrets.confirmListener,
        secrets.sessionId,
        keys.sendKey,
        keys.receiveKey,
        keys.sessionId,
      ]) {
        expect(bytes.every((byte) => byte == 0), isTrue);
      }
    });
  });

  test('the key schedule matches an independent implementation', () {
    // scalars 7 and 9, computed with Python cryptography from session.md
    final dialer = privateKeyFromScalar(Uint8List(32)..[31] = 7);
    final listener = privateKeyFromScalar(Uint8List(32)..[31] = 9);
    final secrets = deriveHandshakeSecrets(
      ownEphemeral: dialer,
      peerEphemeral: publicKeyOf(listener),
      dialerId: dialerId,
      listenerId: listenerId,
      dialerEphemeral: encodePublicKey(publicKeyOf(dialer)),
      listenerEphemeral: encodePublicKey(publicKeyOf(listener)),
    );

    expect(
      hexEncode(secrets.dialerToListener),
      'a9f62016480d20cdbe4e6cdb9f5eb4b27b61c5f6b7fc4f2eb238b32e14efd17e',
    );
    expect(
      hexEncode(secrets.listenerToDialer),
      '7c05c725f93959a6b8eb2297de2863f5ed159dbae48d6b2f1022b626af8dac5f',
    );
    expect(
      hexEncode(secrets.confirmDialer),
      'f5ce8d9a86d2122431a3c8ca221966f65cc9b9d504bc42517f82e9b82860ca85',
    );
    expect(
      hexEncode(secrets.confirmListener),
      'ca70678c4df380625bb658bd801bec6c0489598822170098aec01c1b8da32f3f',
    );
    expect(hexEncode(secrets.sessionId), '71c3f46c5214852e71afb30ccd8e68ce');
  });

  group('signed bytes', () {
    test('hello and reply start with distinct domains', () {
      final ephemeral = encodePublicKey(generateKeyPair().publicKey);
      final hello = helloSigned(
        dialerId: dialerId,
        listenerId: listenerId,
        dialerEphemeral: ephemeral,
      );
      final reply = replySigned(
        dialerId: dialerId,
        listenerId: listenerId,
        dialerEphemeral: ephemeral,
        listenerEphemeral: ephemeral,
      );

      expect(ascii.decode(hello.sublist(0, 20)), 'ios-session-hello-v1');
      expect(ascii.decode(reply.sublist(0, 20)), 'ios-session-reply-v1');
      expect(hello, hasLength(20 + 36 + 36 + 69));
      expect(reply, hasLength(20 + 36 + 36 + 69 + 69));
    });
  });

  group('steps', () {
    final ephemeral = encodePublicKey(generateKeyPair().publicKey);
    final signature = Uint8List(64)..fillRange(0, 64, 0x55);
    final confirmation = Uint8List(32)..fillRange(0, 32, 0x66);

    test('step 1 is 173 bytes and decodes back', () {
      final encoded = HandshakeHello(
        dialerId: dialerId,
        ephemeral: ephemeral,
        signature: signature,
      ).encode();
      final decoded = HandshakeHello.decode(encoded);

      expect(encoded, hasLength(173));
      expect(decoded.dialerId, dialerId);
      expect(decoded.ephemeral, ephemeral);
      expect(decoded.signature, signature);
    });

    test('step 2 is 173 bytes and decodes back', () {
      final encoded = HandshakeReply(
        ephemeral: ephemeral,
        signature: signature,
        confirmation: confirmation,
      ).encode();
      final decoded = HandshakeReply.decode(encoded);

      expect(encoded, hasLength(173));
      expect(decoded.ephemeral, ephemeral);
      expect(decoded.signature, signature);
      expect(decoded.confirmation, confirmation);
    });

    test('step 3 is 36 bytes and decodes back', () {
      final encoded = HandshakeConfirm(confirmation).encode();

      expect(encoded, hasLength(36));
      expect(HandshakeConfirm.decode(encoded).confirmation, confirmation);
    });

    test('a step of the wrong length is refused', () {
      final hello = HandshakeHello(
        dialerId: dialerId,
        ephemeral: ephemeral,
        signature: signature,
      ).encode();

      expect(
        () => HandshakeHello.decode(Uint8List.fromList([...hello, 0])),
        throwsA(isA<ProtocolException>()),
      );
      expect(
        () => HandshakeHello.decode(hello.sublist(0, 172)),
        throwsA(isA<ProtocolException>()),
      );
      expect(
        () => HandshakeConfirm.decode(hello),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('a step whose fields have the wrong sizes is refused', () {
      // 173 bytes in total, but the id field claims 33 bytes
      final shifted = HandshakeHello(
        dialerId: dialerId,
        ephemeral: ephemeral,
        signature: signature,
      ).encode();
      shifted[3] = 33;

      expect(
        () => HandshakeHello.decode(shifted),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('peer ephemeral', () {
    test('a fresh ephemeral is accepted', () {
      final ephemeral = encodePublicKey(generateKeyPair().publicKey);

      expect(
        acceptEphemeral(ephemeral, forbidden: [Uint8List(65)]),
        isNotNull,
      );
    });

    test('an ephemeral equal to a forbidden key is refused', () {
      final known = encodePublicKey(generateKeyPair().publicKey);

      expect(
        () => acceptEphemeral(known, forbidden: [known]),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('an ephemeral that is not a P-256 point is refused', () {
      final ephemeral = encodePublicKey(generateKeyPair().publicKey);
      final offCurve = Uint8List.fromList(ephemeral)..[64] ^= 0x01;
      final compressed = Uint8List.fromList(ephemeral)..[0] = 0x02;

      for (final bad in [offCurve, compressed, ephemeral.sublist(0, 64)]) {
        expect(
          () => acceptEphemeral(bad, forbidden: const []),
          throwsA(isA<ProtocolException>()),
        );
      }
    });
  });
}
