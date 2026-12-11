import 'dart:convert';
import 'dart:typed_data';

import 'package:registry_client/registry_client.dart';
import 'package:registry_client/src/codec.dart';
import 'package:registry_client/src/crypto.dart';
import 'package:test/test.dart';

Uint8List payloadOf(List<int> signed, List<int> signature) => (FieldWriter()
      ..field(signed)
      ..field(signature))
    .take();

Uint8List flipped(Uint8List bytes, int index) =>
    Uint8List.fromList(bytes)..[index] ^= 0x01;

void main() {
  late Identity alice;
  late Identity bob;
  late Identity carol;

  setUpAll(() async {
    alice = await Identity.generate();
    bob = await Identity.generate();
    carol = await Identity.generate();
  });

  group('conversation id', () {
    test('both peers derive the same id', () {
      expect(
        conversationIdOf(alice.id, bob.id),
        conversationIdOf(bob.id, alice.id),
      );
    });

    test('another pair gets another id', () {
      expect(
        conversationIdOf(alice.id, bob.id),
        isNot(conversationIdOf(alice.id, carol.id)),
      );
    });

    test('it is the hash of the domain and both ids in byte order', () {
      final a = hexDecode(alice.id);
      final b = hexDecode(bob.id);
      final aFirst = hexEncode(a).compareTo(hexEncode(b)) < 0;
      final expected = sha256Of(
        (FieldWriter()
              ..raw(utf8.encode('ios-chat-conv-v1'))
              ..field(aFirst ? a : b)
              ..field(aFirst ? b : a))
            .take(),
      );
      expect(conversationIdOf(alice.id, bob.id), expected);
    });

    test('a conversation with oneself is refused', () {
      expect(
        () => conversationIdOf(alice.id, alice.id),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('message', () {
    test('the recipient opens what the author composed', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('salut'),
      );
      final opened = openMessage(
        recipient: bob,
        author: alice.card,
        payload: sent.payload,
      );
      expect(opened.text, 'salut');
      expect(opened.seq, 1);
      expect(opened.msgId, sent.msgId);
      expect(opened.authorId, hexDecode(alice.id));
      expect(opened.conversationId, conversationIdOf(alice.id, bob.id));
    });

    test('the signed bytes follow the canonical layout', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 7,
        body: utf8.encode('abc'),
        now: DateTime.fromMillisecondsSinceEpoch(1000, isUtc: true),
      );
      final reader = FieldReader(sent.signed);
      expect(utf8.decode(reader.raw(15)), 'ios-chat-msg-v1');
      expect(reader.field(), conversationIdOf(alice.id, bob.id));
      expect(reader.field(), hexDecode(alice.id));
      expect(reader.field(), [0, 0, 0, 0, 0, 0, 0, 7]);
      expect(reader.field(), [0, 0, 0, 0, 0, 0, 0x03, 0xe8]);
      final keys = reader.field();
      expect(keys, hasLength(keysEntryLength));
      expect(keys.sublist(0, 32), hexDecode(bob.id));
      expect(keys[32], 0x04);
      expect(reader.field(), hasLength(3 + 16));
      reader.expectEnd();
    });

    test('msg_id is the hash of the signed bytes, not of the signature',
        () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      expect(sent.msgId, sha256Of(sent.signed));
    });

    test('a malleated signature still gives the same msg_id', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      final s = bytesToScalar(sent.signature.sublist(32));
      final malleated = Uint8List.fromList([
        ...sent.signature.sublist(0, 32),
        ...scalarToBytes(p256.n - s),
      ]);
      expect(malleated, isNot(sent.signature));

      final opened = openMessage(
        recipient: bob,
        author: alice.card,
        payload: payloadOf(sent.signed, malleated),
      );
      expect(opened.msgId, sent.msgId);
    });

    test('every message gets its own key and ephemeral', () async {
      final a = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('same'),
      );
      final b = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('same'),
      );
      expect(a.signed, isNot(b.signed));
    });

    test('a tampered body is refused', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('pay 10'),
      );
      final tampered = flipped(sent.signed, sent.signed.length - 1);
      expect(
        () => openMessage(
          recipient: bob,
          author: alice.card,
          payload: payloadOf(tampered, sent.signature),
        ),
        throwsA(isA<MessageAuthenticityException>()),
      );
    });

    test('a tampered sequence number is refused', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      final seqIndex = 15 + 36 + 36 + 4 + 7;
      expect(
        () => openMessage(
          recipient: bob,
          author: alice.card,
          payload: payloadOf(flipped(sent.signed, seqIndex), sent.signature),
        ),
        throwsA(isA<MessageAuthenticityException>()),
      );
    });

    test('a message signed by someone else is refused', () async {
      final forged = await composeMessage(
        author: carol,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      expect(
        () => openMessage(
          recipient: bob,
          author: alice.card,
          payload: forged.payload,
        ),
        throwsA(isA<MessageAuthenticityException>()),
      );
    });

    test('a message for another recipient is refused', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: carol.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      expect(
        () => openMessage(
          recipient: bob,
          author: alice.card,
          payload: sent.payload,
        ),
        throwsA(isA<MessageAuthenticityException>()),
      );
    });

    test('a signature of the wrong length is refused', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      expect(
        () => openMessage(
          recipient: bob,
          author: alice.card,
          payload: payloadOf(sent.signed, sent.signature.sublist(0, 63)),
        ),
        throwsA(isA<MessageAuthenticityException>()),
      );
    });

    test('trailing bytes after the signature are refused', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      expect(
        () => openMessage(
          recipient: bob,
          author: alice.card,
          payload: Uint8List.fromList([...sent.payload, 0]),
        ),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('a sequence number of 0 is refused when composing', () {
      expect(
        () => composeMessage(
          author: alice,
          recipient: bob.card,
          seq: 0,
          body: utf8.encode('x'),
        ),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('the body cap is enforced when composing, not when framing', () async {
      final atCap = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: Uint8List(maxMessageBody),
      );
      expect(atCap.payload.length + 16, 64880);
      expect(
        () => composeMessage(
          author: alice,
          recipient: bob.card,
          seq: 1,
          body: Uint8List(maxMessageBody + 1),
        ),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('ack', () {
    test('the author opens the ack of the recipient', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      final received = openMessage(
        recipient: bob,
        author: alice.card,
        payload: sent.payload,
      );
      final ack = await composeAck(acker: bob, message: received);
      final opened = openAck(
        author: alice,
        acker: bob.card,
        payload: ack.payload,
      );
      expect(opened.msgId, sent.msgId);
      expect(opened.conversationId, conversationIdOf(alice.id, bob.id));
      expect(opened.ackerId, hexDecode(bob.id));
    });

    test('a tampered ack is refused', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      final received = openMessage(
        recipient: bob,
        author: alice.card,
        payload: sent.payload,
      );
      final ack = await composeAck(acker: bob, message: received);
      final msgIdIndex = 15 + 36 + 4;
      expect(
        () => openAck(
          author: alice,
          acker: bob.card,
          payload: payloadOf(flipped(ack.signed, msgIdIndex), ack.signature),
        ),
        throwsA(isA<MessageAuthenticityException>()),
      );
    });

    test('an ack from another conversation is refused', () async {
      final sent = await composeMessage(
        author: carol,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      final received = openMessage(
        recipient: bob,
        author: carol.card,
        payload: sent.payload,
      );
      final ack = await composeAck(acker: bob, message: received);
      expect(
        () => openAck(author: alice, acker: bob.card, payload: ack.payload),
        throwsA(isA<MessageAuthenticityException>()),
      );
    });

    test('an ack cannot be forged for someone else', () async {
      final sent = await composeMessage(
        author: alice,
        recipient: bob.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      final received = openMessage(
        recipient: bob,
        author: alice.card,
        payload: sent.payload,
      );
      final forged = await composeAck(acker: carol, message: received);
      expect(
        () => openAck(author: alice, acker: bob.card, payload: forged.payload),
        throwsA(isA<MessageAuthenticityException>()),
      );
    });

    test('a message is never accepted as an ack', () async {
      final sent = await composeMessage(
        author: bob,
        recipient: alice.card,
        seq: 1,
        body: utf8.encode('x'),
      );
      expect(
        () => openAck(author: alice, acker: bob.card, payload: sent.payload),
        throwsA(isA<MessageAuthenticityException>()),
      );
    });
  });
}
