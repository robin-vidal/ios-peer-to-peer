import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:p2pchat/data/local_store.dart';
import 'package:p2pchat/secure_enclave_signing.dart';

class _FakeSigning implements SecureEnclaveSigning {
  final List<String> excludedPaths = [];
  int keyRequests = 0;

  @override
  Future<Uint8List> getOrCreateStorageKey() async {
    keyRequests++;
    return Uint8List.fromList(List<int>.filled(32, 3));
  }

  @override
  Future<void> excludeFromBackup(String path) async {
    excludedPaths.add(path);
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('local-store');
  });

  tearDown(() => root.delete(recursive: true));

  test('opening the outbox store creates and excludes its directory', () async {
    final signing = _FakeSigning();
    final directory = Directory('${root.path}/outbox');
    final store = await LocalStore(
      signing: signing,
    ).openOutboxStore(directory);

    expect(await directory.exists(), isTrue);
    expect(signing.excludedPaths, [directory.path]);
    expect(signing.keyRequests, 1);

    await store.save([]);
    expect(await store.load(), isEmpty);
  });

  test('opening the ledger store creates and excludes its directory', () async {
    final signing = _FakeSigning();
    final directory = Directory('${root.path}/ledger');
    final store = await LocalStore(
      signing: signing,
    ).openLedgerStore(directory);

    expect(await directory.exists(), isTrue);
    expect(signing.excludedPaths, [directory.path]);
    expect(await store.load('conversation-1'), isNull);
  });
}
