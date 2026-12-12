import 'dart:io';
import 'dart:typed_data';

import 'package:p2pchat/secure_enclave_signing.dart';
import 'package:registry_client/registry_client.dart';

/// Builds the encrypted-at-rest outbox and ledger stores used to hold a
/// conversation's local state, backed by a Keychain-held AES key
/// (`ThisDeviceOnly`) and a directory excluded from backup.
class LocalStore {
  LocalStore({SecureEnclaveSigning? signing})
    : _signing = signing ?? SecureEnclaveSigning();

  final SecureEnclaveSigning _signing;

  Future<EncryptedFileOutboxStore> openOutboxStore(Directory directory) async {
    final key = await _prepare(directory);
    return EncryptedFileOutboxStore(
      file: File('${directory.path}/outbox.json'),
      key: key,
    );
  }

  Future<EncryptedFileLedgerStore> openLedgerStore(Directory directory) async {
    final key = await _prepare(directory);
    return EncryptedFileLedgerStore(directory, key: key);
  }

  Future<Uint8List> _prepare(Directory directory) async {
    final key = await _signing.getOrCreateStorageKey();
    await directory.create(recursive: true);
    await _signing.excludeFromBackup(directory.path);
    return key;
  }
}
