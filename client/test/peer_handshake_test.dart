import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:registry_client/registry_client.dart';
import 'package:registry_client/src/chat_message.dart' show rawId;
import 'package:registry_client/src/crypto.dart';
import 'package:registry_client/src/session_handshake.dart';
import 'package:test/test.dart';

import 'support/peers.dart';

void main() {
  late Identity alice;
  late Identity bob;
  late Map<String, ContactCard> aliceContacts;
  late Map<String, ContactCard> bobContacts;

  setUp(() async {
    alice = await Identity.generate();
    bob = await Identity.generate();
    aliceContacts = {bob.id: bob.card};
    bobContacts = {alice.id: alice.card};
  });

  DialerHandshake aliceDials() => dialerHandshake(
      identity: alice, lookupContact: (id) => aliceContacts[id]);

  ListenerHandshake bobListens() =>
      listenerHandshake(identity: bob, lookupContact: (id) => bobContacts[id]);

  Future<(FrameConnection, FrameConnection)> pair() async {
    final (dialer, listener, dispose) = await connectedPair();
    addTearDown(dispose);
    return (dialer, listener);
  }

  Uint8List freshEphemeral() => encodePublicKey(generateKeyPair().publicKey);

  Future<Uint8List> signedHello(
    Identity author,
    Uint8List ephemeral, {
    Identity? to,
  }) async {
    final signature = await author.sign(
      helloSigned(
        dialerId: rawId(author.id),
        listenerId: rawId((to ?? bob).id),
        dialerEphemeral: ephemeral,
      ),
    );
    return HandshakeHello(
      dialerId: rawId(author.id),
      ephemeral: ephemeral,
      signature: signature,
    ).encode();
  }

  Future<Frame> nextFrame(FrameConnection connection) async =>
      (await connection.next().timeout(const Duration(seconds: 5)))!;

  void expectWiped(SessionKeys keys) {
    for (final bytes in [keys.sendKey, keys.receiveKey, keys.sessionId]) {
      expect(bytes.every((byte) => byte == 0), isTrue);
    }
  }

  test('both sides derive matching keys and the listener names the dialer',
      () async {
    final (dialerSide, listenerSide) = await pair();
    final admitted = <String>[];

    final listening = bobListens()(listenerSide, (id) {
      admitted.add(id);
      return true;
    });
    final dialerKeys = await aliceDials()(dialerSide, bob.id);
    final (contactId, listenerKeys) = await listening;

    expect(contactId, alice.id);
    expect(admitted, [alice.id]);
    expect(dialerKeys.sendKey, listenerKeys.receiveKey);
    expect(dialerKeys.receiveKey, listenerKeys.sendKey);
    expect(dialerKeys.sessionId, listenerKeys.sessionId);
    expect(dialerKeys.sendKey, isNot(dialerKeys.receiveKey));
  });

  test('two handshakes of the same pair derive different keys', () async {
    final first = await pair();
    final second = await pair();

    final listeningFirst = bobListens()(first.$2, (_) => true);
    final keysFirst = await aliceDials()(first.$1, bob.id);
    await listeningFirst;
    final listeningSecond = bobListens()(second.$2, (_) => true);
    final keysSecond = await aliceDials()(second.$1, bob.id);
    await listeningSecond;

    expect(keysFirst.sendKey, isNot(keysSecond.sendKey));
    expect(keysFirst.sessionId, isNot(keysSecond.sessionId));
  });

  group('the listener refuses', () {
    test('a hello signed by another key than the card names', () async {
      final mallory = await Identity.generate();
      final (dialerSide, listenerSide) = await pair();
      var admitCalls = 0;

      final listening = bobListens()(listenerSide, (_) {
        admitCalls++;
        return true;
      });
      final ephemeral = freshEphemeral();
      final forged = HandshakeHello.decode(await signedHello(alice, ephemeral));
      final malloryHello = HandshakeHello.decode(
        await signedHello(mallory, ephemeral),
      );
      await dialerSide.send(
        FrameType.handshake,
        HandshakeHello(
          dialerId: forged.dialerId,
          ephemeral: ephemeral,
          signature: malloryHello.signature,
        ).encode(),
      );

      await expectLater(listening, throwsA(isA<ProtocolException>()));
      expect(admitCalls, 0);
    });

    test('a hello whose ephemeral was substituted in transit', () async {
      final (dialerSide, listenerSide) = await pair();
      var admitCalls = 0;

      final listening = bobListens()(listenerSide, (_) {
        admitCalls++;
        return true;
      });
      final genuine =
          HandshakeHello.decode(await signedHello(alice, freshEphemeral()));
      await dialerSide.send(
        FrameType.handshake,
        HandshakeHello(
          dialerId: genuine.dialerId,
          ephemeral: freshEphemeral(),
          signature: genuine.signature,
        ).encode(),
      );

      await expectLater(listening, throwsA(isA<ProtocolException>()));
      expect(admitCalls, 0);
    });

    test('a replayed hello, at the confirmation', () async {
      final recorded = await signedHello(alice, freshEphemeral());
      final (dialerSide, listenerSide) = await pair();
      final admitted = <String>[];

      final listening = bobListens()(listenerSide, (id) {
        admitted.add(id);
        return true;
      });
      await dialerSide.send(FrameType.handshake, recorded);
      final reply = await nextFrame(dialerSide);
      expect(reply.type, FrameType.handshake);
      final guessed = Uint8List(32);
      await dialerSide.send(
        FrameType.handshake,
        HandshakeConfirm(guessed).encode(),
      );

      await expectLater(listening, throwsA(isA<ProtocolException>()));
      expect(admitted, [alice.id]);
    });

    test('a hello alice addressed to another contact', () async {
      final carol = await Identity.generate();
      final (dialerSide, listenerSide) = await pair();
      var admitCalls = 0;

      final listening = bobListens()(listenerSide, (_) {
        admitCalls++;
        return true;
      });
      await dialerSide.send(
        FrameType.handshake,
        await signedHello(alice, freshEphemeral(), to: carol),
      );

      await expectLater(listening, throwsA(isA<ProtocolException>()));
      expect(admitCalls, 0);
    });

    test('a hello from an unknown contact', () async {
      bobContacts.clear();
      final (dialerSide, listenerSide) = await pair();
      var admitCalls = 0;

      final listening = bobListens()(listenerSide, (_) {
        admitCalls++;
        return true;
      });
      await dialerSide.send(
        FrameType.handshake,
        await signedHello(alice, freshEphemeral()),
      );

      await expectLater(listening, throwsA(isA<ProtocolException>()));
      expect(admitCalls, 0);
    });

    test('a contact card whose keys do not give its id', () async {
      final other = await Identity.generate();
      bobContacts[alice.id] = other.card;
      final (dialerSide, listenerSide) = await pair();

      final listening = bobListens()(listenerSide, (_) => true);
      await dialerSide.send(
        FrameType.handshake,
        await signedHello(alice, freshEphemeral()),
      );

      await expectLater(listening, throwsA(isA<ProtocolException>()));
    });

    test('an ephemeral equal to a long term key', () async {
      final (dialerSide, listenerSide) = await pair();
      var admitCalls = 0;

      final listening = bobListens()(listenerSide, (_) {
        admitCalls++;
        return true;
      });
      await dialerSide.send(
        FrameType.handshake,
        await signedHello(alice, alice.signingPublicKey),
      );

      await expectLater(listening, throwsA(isA<ProtocolException>()));
      expect(admitCalls, 0);
    });

    test('a dialer it does not admit', () async {
      final (dialerSide, listenerSide) = await pair();

      final listening = bobListens()(listenerSide, (_) => false);
      await dialerSide.send(
        FrameType.handshake,
        await signedHello(alice, freshEphemeral()),
      );

      await expectLater(listening, throwsA(isA<ProtocolException>()));
    });

    test('a step out of order', () async {
      final (dialerSide, listenerSide) = await pair();

      final listening = bobListens()(listenerSide, (_) => true);
      await dialerSide.send(
        FrameType.handshake,
        HandshakeConfirm(Uint8List(32)).encode(),
      );

      await expectLater(listening, throwsA(isA<ProtocolException>()));
    });

    test('a frame that is not a handshake', () async {
      final (dialerSide, listenerSide) = await pair();

      final listening = bobListens()(listenerSide, (_) => true);
      await dialerSide.send(FrameType.keepalive, const []);

      await expectLater(listening, throwsA(isA<ProtocolException>()));
    });
  });

  group('the dialer refuses', () {
    test('a listener that is not the contact it dialed', () async {
      final carol = await Identity.generate();
      aliceContacts[carol.id] = carol.card;
      final (dialerSide, listenerSide) = await pair();

      final dialing = aliceDials()(dialerSide, carol.id);

      // bob answers a hello meant for carol, under his own key
      final hello = HandshakeHello.decode(
        (await nextFrame(listenerSide)).payload,
      );
      final bobEphemeral = freshEphemeral();
      final signature = await bob.sign(
        replySigned(
          dialerId: hello.dialerId,
          listenerId: rawId(carol.id),
          dialerEphemeral: hello.ephemeral,
          listenerEphemeral: bobEphemeral,
        ),
      );
      await listenerSide.send(
        FrameType.handshake,
        HandshakeReply(
          ephemeral: bobEphemeral,
          signature: signature,
          confirmation: Uint8List(32),
        ).encode(),
      );

      await expectLater(dialing, throwsA(isA<ProtocolException>()));
    });

    test('a reply whose ephemeral was substituted in transit', () async {
      final (aliceSide, relayFromAlice) = await pair();
      final (relayToBob, bobSide) = await pair();

      final listening = bobListens()(bobSide, (_) => true);
      unawaited(listening.then((_) {}, onError: (Object _) {}));
      final dialing = aliceDials()(aliceSide, bob.id);

      final hello = await nextFrame(relayFromAlice);
      await relayToBob.send(FrameType.handshake, hello.payload);
      final reply =
          HandshakeReply.decode((await nextFrame(relayToBob)).payload);
      await relayFromAlice.send(
        FrameType.handshake,
        HandshakeReply(
          ephemeral: freshEphemeral(),
          signature: reply.signature,
          confirmation: reply.confirmation,
        ).encode(),
      );

      await expectLater(dialing, throwsA(isA<ProtocolException>()));
    });

    test('a dialed contact it does not know', () async {
      final (dialerSide, _) = await pair();
      final stranger = await Identity.generate();

      await expectLater(
        aliceDials()(dialerSide, stranger.id),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('over a dialer and a listener', () {
    test('a session opens on both sides with matching keys', () async {
      final bobSessions = SessionTable();
      final opened = <PeerSession>[];
      final listener = await PeerListener.bind(
        address: InternetAddress.loopbackIPv4,
        port: 0,
        sessions: bobSessions,
        handshake: bobListens(),
        onSession: opened.add,
      );
      addTearDown(listener.close);

      final session = await PeerDialer(
        sessions: SessionTable(),
        handshake: aliceDials(),
        lookup: (_) async =>
            PeerAddress(host: '127.0.0.1', port: listener.port),
      ).connect(bob.id);
      addTearDown(session.close);
      await eventually(() => opened.length == 1);
      addTearDown(opened.single.close);

      expect(opened.single.contactId, alice.id);
      expect(session.keys.sendKey, opened.single.keys.receiveKey);
      expect(session.keys.receiveKey, opened.single.keys.sendKey);
    });

    test('a replayed hello leaves no session and no reservation behind',
        () async {
      final bobSessions = SessionTable();
      final opened = <PeerSession>[];
      final listener = await PeerListener.bind(
        address: InternetAddress.loopbackIPv4,
        port: 0,
        sessions: bobSessions,
        handshake: bobListens(),
        onSession: opened.add,
      );
      addTearDown(listener.close);

      final replayer = FrameConnection(
        await dialPeer(host: InternetAddress.loopbackIPv4, port: listener.port),
      );
      addTearDown(replayer.close);
      await replayer.send(
        FrameType.handshake,
        await signedHello(alice, freshEphemeral()),
      );
      await nextFrame(replayer);
      expect(bobSessions.isTaken(alice.id), isTrue);
      await replayer.send(
        FrameType.handshake,
        HandshakeConfirm(Uint8List(32)).encode(),
      );

      expect(await replayer.next().timeout(const Duration(seconds: 5)), isNull);
      await eventually(() => !bobSessions.isTaken(alice.id));
      expect(opened, isEmpty);
      expect(listener.pendingHandshakes, 0);
    });

    test('a closed session wipes the keys it derived', () async {
      final (dialerSide, listenerSide) = await pair();
      final listening = bobListens()(listenerSide, (_) => true);
      final keys = await aliceDials()(dialerSide, bob.id);
      await listening;
      final session = PeerSession.open(
        contactId: bob.id,
        role: PeerRole.dialer,
        keys: keys,
        connection: dialerSide,
        table: SessionTable()..reserve(bob.id),
      );

      await session.close();

      expectWiped(keys);
    });
  });
}
