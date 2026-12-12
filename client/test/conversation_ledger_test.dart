import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:registry_client/registry_client.dart';
import 'package:test/test.dart';

final Uint8List testStorageKey = Uint8List.fromList(List<int>.filled(32, 7));

Future<OutgoingMessage> fromAlice(Identity alice, Identity bob, int seq) =>
    composeMessage(
      author: alice,
      recipient: bob.card,
      seq: seq,
      body: utf8.encode('message $seq'),
    );

void main() {
  late Identity alice;
  late Identity bob;

  setUpAll(() async {
    alice = await Identity.generate();
    bob = await Identity.generate();
  });

  Future<ConversationLedger> bobLedger([LedgerStore? store]) =>
      ConversationLedger.open(
        self: bob,
        contact: alice.card,
        store: store ?? MemoryLedgerStore(),
      );

  group('sending', () {
    test('sequence numbers start at 1 and have no gaps', () async {
      final ledger = await ConversationLedger.open(
        self: alice,
        contact: bob.card,
        store: MemoryLedgerStore(),
      );
      final seqs = [
        for (var i = 0; i < 5; i++)
          (await ledger.compose(utf8.encode('m$i'))).seq,
      ];
      expect(seqs, [1, 2, 3, 4, 5]);
      expect(ledger.nextSendSeq, 6);
    });

    test('concurrent composes never share a sequence number', () async {
      final ledger = await ConversationLedger.open(
        self: alice,
        contact: bob.card,
        store: MemoryLedgerStore(),
      );
      final sent = await Future.wait([
        for (var i = 0; i < 10; i++) ledger.compose(utf8.encode('m$i')),
      ]);
      expect(sent.map((m) => m.seq).toSet(), hasLength(10));
    });

    test('a sent message stays unacked until its ack arrives', () async {
      final aliceLedger = await ConversationLedger.open(
        self: alice,
        contact: bob.card,
        store: MemoryLedgerStore(),
      );
      final ledger = await bobLedger();
      final sent = await aliceLedger.compose(utf8.encode('hi'));
      expect(aliceLedger.unacked, hasLength(1));

      final result = await ledger.receive(sent.payload);
      final ack = await ledger.acknowledge(result.delivered.single);

      expect(await aliceLedger.receiveAck(ack.payload), isTrue);
      expect(aliceLedger.unacked, isEmpty);
      expect(await aliceLedger.receiveAck(ack.payload), isFalse);
    });

    test('an oversized body is refused before a sequence is used', () async {
      final ledger = await ConversationLedger.open(
        self: alice,
        contact: bob.card,
        store: MemoryLedgerStore(),
      );
      expect(
        ledger.compose(Uint8List(maxMessageBody + 1)),
        throwsA(isA<ProtocolException>()),
      );
      await Future<void>.delayed(Duration.zero);
      expect(ledger.nextSendSeq, 1);
    });
  });

  group('receiving', () {
    test('messages in order are delivered', () async {
      final ledger = await bobLedger();
      for (var seq = 1; seq <= 3; seq++) {
        final result =
            await ledger.receive((await fromAlice(alice, bob, seq)).payload);
        expect(result.outcome, ReceiveOutcome.delivered);
        expect(result.delivered.single.seq, seq);
      }
      expect(ledger.nextExpectedSeq, 4);
    });

    test('a replayed message is dropped as a duplicate', () async {
      final ledger = await bobLedger();
      final first = await fromAlice(alice, bob, 1);
      await ledger.receive(first.payload);

      final replay = await ledger.receive(first.payload);
      expect(replay.outcome, ReceiveOutcome.duplicate);
      expect(replay.delivered, isEmpty);
      expect(ledger.nextExpectedSeq, 2);
    });

    test('a missing sequence number holds what follows', () async {
      final ledger = await bobLedger();
      final one = await fromAlice(alice, bob, 1);
      final two = await fromAlice(alice, bob, 2);
      final three = await fromAlice(alice, bob, 3);

      await ledger.receive(one.payload);
      final early = await ledger.receive(three.payload);
      expect(early.outcome, ReceiveOutcome.held);
      expect(early.delivered, isEmpty);
      expect(ledger.isIncomplete, isTrue);
      expect(ledger.missingFrom, 2);

      final filled = await ledger.receive(two.payload);
      expect(filled.outcome, ReceiveOutcome.delivered);
      expect(filled.delivered.map((m) => m.seq).toList(), [2, 3]);
      expect(ledger.isIncomplete, isFalse);
      expect(ledger.nextExpectedSeq, 4);
    });

    test('a held message that arrives twice is held once', () async {
      final ledger = await bobLedger();
      final three = await fromAlice(alice, bob, 3);
      await ledger.receive(three.payload);
      final again = await ledger.receive(three.payload);
      expect(again.outcome, ReceiveOutcome.duplicate);
    });

    test('a counter reset is surfaced and never accepted silently', () async {
      final ledger = await bobLedger();
      for (var seq = 1; seq <= 3; seq++) {
        await ledger.receive((await fromAlice(alice, bob, seq)).payload);
      }

      final reset = await fromAlice(alice, bob, 1);
      final result = await ledger.receive(reset.payload);
      expect(result.outcome, ReceiveOutcome.counterReset);
      expect(result.delivered, isEmpty);
      expect(ledger.pendingReset!.msgId, reset.msgId);
      expect(ledger.nextExpectedSeq, 4);

      final delivered = await ledger.acceptCounterReset();
      expect(delivered.single.msgId, reset.msgId);
      expect(ledger.nextExpectedSeq, 2);
      expect(ledger.pendingReset, isNull);
    });

    test('a rejected counter reset changes nothing', () async {
      final ledger = await bobLedger();
      for (var seq = 1; seq <= 2; seq++) {
        await ledger.receive((await fromAlice(alice, bob, seq)).payload);
      }
      await ledger.receive((await fromAlice(alice, bob, 1)).payload);
      ledger.rejectCounterReset();
      expect(ledger.pendingReset, isNull);
      expect(ledger.nextExpectedSeq, 3);
    });

    test('only a delivered message can be acknowledged', () async {
      final ledger = await bobLedger();
      final three = await fromAlice(alice, bob, 3);
      await ledger.receive(three.payload);
      final opened = openMessage(
        recipient: bob,
        author: alice.card,
        payload: three.payload,
      );
      expect(
        () => ledger.acknowledge(opened),
        throwsA(isA<StateError>()),
      );
    });

    test('held messages are capped', () async {
      final ledger = await bobLedger();
      for (var seq = 2; seq < 2 + maxHeldMessages; seq++) {
        await ledger.receive((await fromAlice(alice, bob, seq)).payload);
      }
      final over = await ledger.receive(
        (await fromAlice(alice, bob, 2 + maxHeldMessages)).payload,
      );
      expect(over.outcome, ReceiveOutcome.dropped);
    });
  });

  group('persistence', () {
    late Directory directory;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('ledger');
    });

    tearDownAll(() => directory.delete(recursive: true));

    test('counters survive a restart', () async {
      final store = FileLedgerStore(Directory('${directory.path}/restart'));
      final aliceLedger = await ConversationLedger.open(
        self: alice,
        contact: bob.card,
        store: store,
      );
      await aliceLedger.compose(utf8.encode('one'));
      await aliceLedger.compose(utf8.encode('two'));

      final reopened = await ConversationLedger.open(
        self: alice,
        contact: bob.card,
        store: FileLedgerStore(Directory('${directory.path}/restart')),
      );
      expect(reopened.nextSendSeq, 3);
      expect(reopened.unacked, hasLength(2));
      expect((await reopened.compose(utf8.encode('three'))).seq, 3);
    });

    test('a replay after a restart is still a duplicate', () async {
      final path = '${directory.path}/replay';
      final first = await fromAlice(alice, bob, 1);
      final ledger = await bobLedger(FileLedgerStore(Directory(path)));
      await ledger.receive(first.payload);

      final reopened = await bobLedger(FileLedgerStore(Directory(path)));
      expect(reopened.nextExpectedSeq, 2);
      final replay = await reopened.receive(first.payload);
      expect(replay.outcome, ReceiveOutcome.duplicate);
    });

    test('a corrupt state file is refused', () async {
      final path = '${directory.path}/corrupt';
      final ledger = await bobLedger(FileLedgerStore(Directory(path)));
      await ledger.receive((await fromAlice(alice, bob, 1)).payload);
      final file = File('$path/${ledger.conversationId}.json');
      await file.writeAsString('{"version":1,"nextSend":0}');

      expect(
        bobLedger(FileLedgerStore(Directory(path))),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('a state file that is not json is refused', () async {
      final path = '${directory.path}/garbage';
      final ledger = await bobLedger(FileLedgerStore(Directory(path)));
      await ledger.receive((await fromAlice(alice, bob, 1)).payload);
      await File('$path/${ledger.conversationId}.json').writeAsString('{');

      expect(
        bobLedger(FileLedgerStore(Directory(path))),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('encrypted persistence', () {
    late Directory directory;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('ledger-encrypted');
    });

    tearDownAll(() => directory.delete(recursive: true));

    test('counters survive a restart, encrypted at rest', () async {
      final path = '${directory.path}/restart';
      final store =
          EncryptedFileLedgerStore(Directory(path), key: testStorageKey);
      final aliceLedger = await ConversationLedger.open(
        self: alice,
        contact: bob.card,
        store: store,
      );
      await aliceLedger.compose(utf8.encode('one'));
      await aliceLedger.compose(utf8.encode('two'));

      final onDisk = await File(
        '$path/${aliceLedger.conversationId}.json',
      ).readAsString();
      final envelope = jsonDecode(onDisk) as Map<String, dynamic>;
      expect(envelope.keys.toSet(), {'version', 'nonce', 'ciphertext'});
      expect(onDisk, isNot(contains('nextSend')));

      final reopened = await ConversationLedger.open(
        self: alice,
        contact: bob.card,
        store: EncryptedFileLedgerStore(Directory(path), key: testStorageKey),
      );
      expect(reopened.nextSendSeq, 3);
      expect(reopened.unacked, hasLength(2));
    });

    test('the wrong key cannot read a stored ledger', () async {
      final path = '${directory.path}/wrongkey';
      final ledger = await bobLedger(
        EncryptedFileLedgerStore(Directory(path), key: testStorageKey),
      );
      await ledger.receive((await fromAlice(alice, bob, 1)).payload);

      final wrongKey = Uint8List.fromList(List<int>.filled(32, 9));
      expect(
        bobLedger(EncryptedFileLedgerStore(Directory(path), key: wrongKey)),
        throwsA(isA<Exception>()),
      );
    });

    test('a plaintext file is refused, not parsed as ciphertext', () async {
      final path = '${directory.path}/plaintext';
      final ledger = await bobLedger(
        EncryptedFileLedgerStore(Directory(path), key: testStorageKey),
      );
      await ledger.receive((await fromAlice(alice, bob, 1)).payload);
      final file = File('$path/${ledger.conversationId}.json');
      await file.writeAsString(
        jsonEncode({
          'version': 1,
          'conversation': ledger.conversationId,
          'nextSend': 1,
          'nextExpected': 1,
          'known': <String>[],
          'unacked': <String>[],
        }),
      );

      expect(
        bobLedger(EncryptedFileLedgerStore(Directory(path), key: testStorageKey)),
        throwsA(isA<ProtocolException>()),
      );
    });
  });
}
