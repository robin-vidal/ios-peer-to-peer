import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:registry_client/registry_client.dart';
import 'package:test/test.dart';

final Uint8List testStorageKey = Uint8List.fromList(List<int>.filled(32, 7));

const String bob =
    'bb00000000000000000000000000000000000000000000000000000000000000';
const String carol =
    'cc00000000000000000000000000000000000000000000000000000000000000';

List<int> msgId(int n) => List<int>.filled(32, n);

Future<Outbox> filledOutbox(OutboxStore store, int count) async {
  final outbox = await Outbox.open(store: store);
  for (var i = 1; i <= count; i++) {
    await outbox.enqueue(contactId: bob, msgId: msgId(i), payload: [i]);
  }
  return outbox;
}

void main() {
  group('queue', () {
    test('a new message is queued with a visible state', () async {
      final outbox = await Outbox.open(store: MemoryOutboxStore());
      final entry = await outbox.enqueue(
        contactId: bob,
        msgId: msgId(1),
        payload: [1, 2, 3],
      );
      expect(entry.state, OutboxState.queued);
      expect(outbox.stateOf(entry.msgId), OutboxState.queued);
      expect(outbox.length, 1);
    });

    test('the same message queued twice is kept once', () async {
      final outbox = await Outbox.open(store: MemoryOutboxStore());
      final first =
          await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
      final second =
          await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
      expect(second, same(first));
      expect(outbox.length, 1);
    });

    test('the queue refuses messages past its cap', () async {
      final outbox = await Outbox.open(store: MemoryOutboxStore());
      for (var i = 0; i < maxOutboxEntries; i++) {
        final id = Uint8List(32)
          ..[0] = i >> 8
          ..[1] = i & 0xff;
        await outbox.enqueue(contactId: bob, msgId: id, payload: [0]);
      }
      expect(
        outbox.enqueue(contactId: bob, msgId: msgId(0xff), payload: [0]),
        throwsA(isA<OutboxFullException>()),
      );
    });

    test('a bad message id or contact id is refused', () async {
      final outbox = await Outbox.open(store: MemoryOutboxStore());
      expect(
        outbox.enqueue(contactId: bob, msgId: [1, 2], payload: [0]),
        throwsA(isA<ProtocolException>()),
      );
      expect(
        outbox.enqueue(contactId: 'abcd', msgId: msgId(1), payload: [0]),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('a delivered message leaves the queue', () async {
      final outbox = await filledOutbox(MemoryOutboxStore(), 2);
      expect(await outbox.markDelivered(msgId(1)), isTrue);
      expect(outbox.length, 1);
      expect(outbox.stateOf(outbox.entries.single.msgId), OutboxState.queued);
      expect(await outbox.markDelivered(msgId(1)), isFalse);
    });

    test('every state change is published', () async {
      final outbox = await Outbox.open(store: MemoryOutboxStore());
      final seen = <OutboxState>[];
      outbox.changes.listen((entry) => seen.add(entry.state));

      final entry =
          await outbox.enqueue(contactId: bob, msgId: msgId(1), payload: [1]);
      await outbox.markSending(entry);
      await outbox.markSent(entry);
      await outbox.markDelivered(msgId(1));
      await Future<void>.delayed(Duration.zero);

      expect(seen, [
        OutboxState.queued,
        OutboxState.sending,
        OutboxState.sent,
        OutboxState.delivered,
      ]);
    });
  });

  group('persistence', () {
    late Directory directory;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('outbox');
    });

    tearDownAll(() => directory.delete(recursive: true));

    test('queued messages survive an app restart', () async {
      final file = File('${directory.path}/restart/outbox.json');
      final outbox = await filledOutbox(FileOutboxStore(file), 3);
      await outbox.markSent(outbox.entries.first);

      final reopened = await Outbox.open(store: FileOutboxStore(file));
      expect(reopened.length, 3);
      expect(reopened.entries.first.payload, [1]);
      expect(reopened.entries.first.state, OutboxState.sent);
      expect(reopened.entries.last.state, OutboxState.queued);
    });

    test('a message caught mid send is queued again after a restart', () async {
      final file = File('${directory.path}/midsend/outbox.json');
      final outbox = await filledOutbox(FileOutboxStore(file), 1);
      await outbox.markSending(outbox.entries.single);

      final reopened = await Outbox.open(store: FileOutboxStore(file));
      expect(reopened.entries.single.state, OutboxState.queued);
      expect(reopened.entries.single.attempts, 1);
    });

    test('a corrupt outbox file is refused', () async {
      final file = File('${directory.path}/corrupt/outbox.json');
      await file.parent.create(recursive: true);
      await file.writeAsString('{"version":1,"entries":[{"msgId":"zz"}]}');
      expect(
        Outbox.open(store: FileOutboxStore(file)),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('an outbox file that is not json is refused', () async {
      final file = File('${directory.path}/garbage/outbox.json');
      await file.parent.create(recursive: true);
      await file.writeAsString('{');
      expect(
        Outbox.open(store: FileOutboxStore(file)),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  group('encrypted persistence', () {
    late Directory directory;

    setUpAll(() async {
      directory = await Directory.systemTemp.createTemp('outbox-encrypted');
    });

    tearDownAll(() => directory.delete(recursive: true));

    EncryptedFileOutboxStore storeAt(String name) => EncryptedFileOutboxStore(
          file: File('${directory.path}/$name/outbox.json'),
          key: testStorageKey,
        );

    test('queued messages survive a restart, encrypted at rest', () async {
      final file = storeAt('restart');
      final outbox = await filledOutbox(file, 3);
      await outbox.markSent(outbox.entries.first);

      final onDisk = await File(
        '${directory.path}/restart/outbox.json',
      ).readAsString();
      final envelope = jsonDecode(onDisk) as Map<String, dynamic>;
      expect(envelope.keys.toSet(), {'version', 'nonce', 'ciphertext'});
      expect(onDisk, isNot(contains('queuedAt')));

      final reopened = await Outbox.open(store: storeAt('restart'));
      expect(reopened.length, 3);
      expect(reopened.entries.first.payload, [1]);
      expect(reopened.entries.first.state, OutboxState.sent);
    });

    test('the wrong key cannot read a stored outbox', () async {
      await filledOutbox(storeAt('wrongkey'), 1);
      final wrongKey = Uint8List.fromList(List<int>.filled(32, 9));
      final reopened = EncryptedFileOutboxStore(
        file: File('${directory.path}/wrongkey/outbox.json'),
        key: wrongKey,
      );
      expect(reopened.load(), throwsA(isA<Exception>()));
    });

    test('a plaintext file is refused, not parsed as ciphertext', () async {
      final file = File('${directory.path}/plaintext/outbox.json');
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({'version': 1, 'entries': <Object>[]}),
      );
      expect(
        EncryptedFileOutboxStore(file: file, key: testStorageKey).load(),
        throwsA(isA<ProtocolException>()),
      );
    });
  });

  test('contacts with waiting messages are listed once each', () async {
    final outbox = await filledOutbox(MemoryOutboxStore(), 2);
    await outbox.enqueue(contactId: carol, msgId: msgId(9), payload: [9]);
    expect(outbox.contactsWaiting.toList()..sort(), [bob, carol]);
    expect(outbox.pendingFor(carol), hasLength(1));
  });
}
