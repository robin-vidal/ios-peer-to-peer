// Reference client for the red team target of tools/redteam-up.sh.
//
// Loads the two seeded identities from the state directory, creating them on
// the first run, then drives one PUBLISH from alice to bob and one FETCH by
// bob, and prints both contact cards. A tester reads this file to see the
// protocol as code, and runs it to check that the target answers.
//
// dart run tool/redteam_driver.dart <host> <port> <sha256 fingerprint> <state dir>

import 'dart:convert';
import 'dart:io';

import 'package:registry_client/registry_client.dart';

// An address from TEST-NET-1: it routes nowhere, so the smoke test never
// points a tester at a real machine.
const _seededAddress = PeerAddress(host: '192.0.2.10', port: 9100);

Future<void> main(List<String> args) async {
  if (args.length != 4) {
    stderr.writeln(
      'usage: dart run tool/redteam_driver.dart <host> <port> <fingerprint> <state dir>',
    );
    exit(64);
  }
  final host = args[0];
  final port = int.parse(args[1]);
  final fingerprint = args[2];
  final dir = Directory(args[3]);

  final alice = await _seeded(dir, 'alice');
  final bob = await _seeded(dir, 'bob');

  Future<RegistryClient> connectAs(Identity identity) => RegistryClient.connect(
        host: host,
        port: port,
        pinnedSha256: fingerprint,
        identity: identity,
      );

  final aliceClient = await connectAs(alice);
  final bobClient = await connectAs(bob);
  try {
    await aliceClient.publishAddress(to: bob.card, address: _seededAddress);
    final fetched = await bobClient.fetchAddress(of: alice.card);
    if (fetched == null || fetched.address != _seededAddress) {
      stderr.writeln(
          'smoke test failed: bob did not fetch the address alice published');
      exit(1);
    }
  } finally {
    await bobClient.close();
    await aliceClient.close();
  }

  stdout
    ..writeln('smoke test: alice published, bob fetched $_seededAddress')
    ..writeln('alice card: ${alice.card.encode()}')
    ..writeln('bob card:   ${bob.card.encode()}');
}

// The private seeds stay in the state directory, readable by the owner only,
// and are never committed.
Future<Identity> _seeded(Directory dir, String name) async {
  final file = File('${dir.path}/$name.identity.json');
  if (await file.exists()) {
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    return Identity.fromJson(json);
  }
  final identity = await Identity.generate();
  // The file is created empty and locked down before the seed is written, so
  // the private key never exists under the ambient umask.
  await file.create();
  if (!Platform.isWindows) {
    await Process.run('chmod', <String>['600', file.path]);
  }
  await file.writeAsString(jsonEncode(await identity.toJson()));
  return identity;
}
