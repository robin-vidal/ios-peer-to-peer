# p2pchat

Flutter app for the peer to peer chat. iOS is the target. Android and macOS
build for development and for the demo second device.

The long term signing key is hardware-backed: it lives in the Secure Enclave
on iOS and Android Keystore on Android. There is no software signing-key
fallback. If hardware-backed P-256 signing is unavailable, identity
initialization fails explicitly. Android is a supported development target;
macOS builds are for development and do not provide identity support.

Both supported mobile platforms obtain signing operations through their native
key store; the signing private key is never serialized into Dart or app
preferences. The agreement key remains software-backed and is persisted by the
native platform plugin. The app checks hardware availability, initializes the
identity at launch, and displays initialization errors.

Config for the app must be write in .env file based on .env.example to be used in the run command.

A software identity exists for development only, for example on the macOS
demo device. It is chosen at compile time, never at run time: it needs a debug
build and an explicit define, and it is compiled out of profile and release
builds. There is no setting and no fallback that switches to it while the app
runs, since that would let an attacker downgrade the key custody. The software
identity is generated at each launch and is not persisted.
Tests reach that branch through the `softwareIdentity` parameter of
`createAppIdentity`, which defaults to the compile time value and is ignored
outside debug builds, so the suite passes with and without the define.

```sh
flutter run --debug --dart-define=P2P_SOFTWARE_IDENTITY=true --dart-define-from-file=.env
```

Both paths derive the id the same way, from the two public keys.

Protocol and server: [docs/protocol.md](../docs/protocol.md). Dart SDK:
[client](../client).

```sh
flutter analyze
flutter test
flutter run --dart-define-from-file=.env
```
