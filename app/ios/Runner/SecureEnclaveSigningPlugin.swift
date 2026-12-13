import CryptoKit
import Flutter
import Foundation
import LocalAuthentication
import Security

final class SecureEnclaveSigningPlugin: NSObject, FlutterPlugin {
  private static let channelName = "fr.epita.p2pchat/secure_enclave_signing"
  private static let signingKeychainAccount = "long-term-p256-signing-key"
  private static let agreementKeychainAccount = "long-term-p256-agreement-key"
  private static let identityBaselineKeychainAccount = "long-term-p256-identity-baseline"
  private static let storageKeychainAccount = "local-store-aes-256-key"
  private static let keychainService = "fr.epita.p2pchat.signing"
  private static let storageKeyLength = 32

  private static let context = LAContext()

  static func register(with registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: channelName) else {
      return
    }
    register(with: registrar)
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: channelName,
      binaryMessenger: registrar.messenger()
    )
    let instance = SecureEnclaveSigningPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isAvailable":
      result(SecureEnclave.isAvailable)
    case "getIdentity":
      getIdentity(result: result)
    case "createIdentity":
      createIdentity(result: result)
    case "signDigest":
      signDigest(call.arguments, result: result)
    case "deleteIdentity":
      deleteIdentity(result: result)
    case "getOrCreateStorageKey":
      getOrCreateStorageKey(result: result)
    case "excludeFromBackup":
      excludeFromBackup(call.arguments, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func getIdentity(result: @escaping FlutterResult) {
    guard SecureEnclave.isAvailable else {
      result(FlutterError(
        code: "secure-enclave-unavailable",
        message: "Secure Enclave is unavailable on this device.",
        details: nil
      ))
      return
    }

    do {
      let signingStored = try loadValue(account: Self.signingKeychainAccount)
      let agreementStored = try loadValue(account: Self.agreementKeychainAccount)
      if signingStored == nil && agreementStored == nil {
        result(FlutterError(
          code: "key-not-found",
          message: "No identity exists on this device.",
          details: nil
        ))
        return
      }
      guard let signingStored, let agreementStored else {
        throw SigningPluginError.incompleteIdentity
      }
      let signingLoaded = try SecureEnclave.P256.Signing.PrivateKey(
          dataRepresentation: signingStored,
          authenticationContext: Self.context,
        )

      let agreementLoaded = try P256.KeyAgreement.PrivateKey(
          rawRepresentation: agreementStored
        )

      result([
        "signingPublicKey": FlutterStandardTypedData(bytes: signingLoaded.publicKey.x963Representation),
        "agreementSeed": FlutterStandardTypedData(bytes: agreementLoaded.rawRepresentation),
      ])
    } catch {
      result(FlutterError(
        code: "key-load-failed",
        message: "The stored signing key could not be accessed.",
        details: String(describing: error)
      ))
    }
  }

  private func createIdentity(result: @escaping FlutterResult) {
    guard SecureEnclave.isAvailable else {
      result(FlutterError(
        code: "secure-enclave-unavailable",
        message: "Secure Enclave is unavailable on this device.",
        details: nil
      ))
      return
    }

    do {
      let generatedSigningKey = try createPrivateKey()

      let generatedAgreementKey = P256.KeyAgreement.PrivateKey()
      try storeValue(
        generatedAgreementKey.rawRepresentation,
        account: Self.agreementKeychainAccount
      )

      var identityBaseline = generatedSigningKey.publicKey.x963Representation
      identityBaseline.append(generatedAgreementKey.publicKey.x963Representation)
      try storeValue(identityBaseline, account: Self.identityBaselineKeychainAccount)

      result([
        "signingPublicKey": FlutterStandardTypedData(bytes: generatedSigningKey.publicKey.x963Representation),
        "agreementSeed": FlutterStandardTypedData(bytes: generatedAgreementKey.rawRepresentation),
      ])
    } catch {
      result(FlutterError(
        code: "key-creation-failed",
        message: "Secure Enclave key creation failed.",
        details: String(describing: error)
      ))
    }
  }

  private func createPrivateKey() throws -> SecureEnclave.P256.Signing.PrivateKey {
    var accessControlError: Unmanaged<CFError>?
    guard let accessControl = SecAccessControlCreateWithFlags(
      nil,
      kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
      [.privateKeyUsage, .biometryCurrentSet],
      &accessControlError
    ) else {
      throw SigningPluginError.accessControlCreation(
        accessControlError?.takeRetainedValue()
      )
    }

    let key = try SecureEnclave.P256.Signing.PrivateKey(
      compactRepresentable: true,
      accessControl: accessControl,
      authenticationContext: Self.context
    )
    try storeValue(key.dataRepresentation, account: Self.signingKeychainAccount)
    return key
  }

  private func signDigest(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let bytes = arguments as? FlutterStandardTypedData else {
      result(FlutterError(
        code: "invalid-digest",
        message: "The digest must be a 32-byte byte array.",
        details: nil
      ))
      return
    }

    let digest = bytes.data
    guard digest.count == 32 else {
      result(FlutterError(
        code: "invalid-digest",
        message: "The digest must be exactly 32 bytes.",
        details: nil
      ))
      return
    }

    do {
      guard let key = try loadPrivateKey() else {
        result(FlutterError(
          code: "key-not-found",
          message: "No Secure Enclave signing identity exists.",
          details: nil
        ))
        return
      }

      let rawDigest = try RawSHA256Digest(data: digest)
      let signature = try key.signature(for: rawDigest)
      let raw = signature.rawRepresentation
      guard raw.count == 64 else {
        throw SigningPluginError.invalidSignatureLength(raw.count)
      }
      result(FlutterStandardTypedData(bytes: raw))
    } catch {
      result(FlutterError(
        code: "signing-failed",
        message: "The digest could not be signed.",
        details: String(describing: error)
      ))
    }
  }

  private func deleteIdentity(result: @escaping FlutterResult) {
    let signingStatus = deleteStoredValue(account: Self.signingKeychainAccount)
    let agreementStatus = deleteStoredValue(account: Self.agreementKeychainAccount)
    let baselineStatus = deleteStoredValue(account: Self.identityBaselineKeychainAccount)
    let storageStatus = deleteStoredValue(account: Self.storageKeychainAccount)
    if isDeleted(signingStatus) && isDeleted(agreementStatus)
        && isDeleted(baselineStatus) && isDeleted(storageStatus) {
      result(true)
      return
    }
    result(FlutterError(
      code: "key-delete-failed",
      message: "The identity keys could not be deleted.",
      details: [
        "signingStatus": signingStatus,
        "agreementStatus": agreementStatus,
        "baselineStatus": baselineStatus,
        "storageStatus": storageStatus,
      ]
    ))
  }

  private func getOrCreateStorageKey(result: @escaping FlutterResult) {
    do {
      if let existing = try loadValue(account: Self.storageKeychainAccount) {
        result(FlutterStandardTypedData(bytes: existing))
        return
      }
      var generated = Data(count: Self.storageKeyLength)
      let randomStatus = generated.withUnsafeMutableBytes { pointer in
        SecRandomCopyBytes(kSecRandomDefault, Self.storageKeyLength, pointer.baseAddress!)
      }
      guard randomStatus == errSecSuccess else {
        throw SigningPluginError.keychainStatus(randomStatus)
      }
      try storeValue(generated, account: Self.storageKeychainAccount)
      result(FlutterStandardTypedData(bytes: generated))
    } catch {
      result(FlutterError(
        code: "storage-key-failed",
        message: "The local storage key could not be created or loaded.",
        details: String(describing: error)
      ))
    }
  }

  private func excludeFromBackup(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let path = arguments as? String else {
      result(FlutterError(
        code: "invalid-path",
        message: "The path must be a string.",
        details: nil
      ))
      return
    }
    do {
      var url = URL(fileURLWithPath: path)
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try url.setResourceValues(values)
      result(true)
    } catch {
      result(FlutterError(
        code: "exclude-from-backup-failed",
        message: "The path could not be excluded from backup.",
        details: String(describing: error)
      ))
    }
  }

  private func deleteStoredValue(account: String) -> OSStatus {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainService,
      kSecAttrAccount as String: account,
    ]
    return SecItemDelete(query as CFDictionary)
  }

  private func isDeleted(_ status: OSStatus) -> Bool {
    status == errSecSuccess || status == errSecItemNotFound
  }

  private func loadPrivateKey() throws -> SecureEnclave.P256.Signing.PrivateKey? {
    guard let stored = try loadValue(account: Self.signingKeychainAccount) else {
      return nil
    }
    return try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: stored, authenticationContext: Self.context)
  }

  private func loadValue(account: String) throws -> Data? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainService,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]

    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecItemNotFound {
      return nil
    }
    guard status == errSecSuccess, let data = item as? Data else {
      throw SigningPluginError.keychainStatus(status)
    }
    return data
  }

  private func storeValue(_ data: Data, account: String) throws {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainService,
      kSecAttrAccount as String: account,
    ]
    let deleteStatus = SecItemDelete(query as CFDictionary)
    guard isDeleted(deleteStatus) else {
      throw SigningPluginError.keychainStatus(deleteStatus)
    }

    let attributes: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Self.keychainService,
      kSecAttrAccount as String: account,
      kSecValueData as String: data,
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]

    let status = SecItemAdd(attributes as CFDictionary, nil)
    guard status == errSecSuccess else {
      throw SigningPluginError.keychainStatus(status)
    }
  }
}

private enum SigningPluginError: Error {
  case keychainStatus(OSStatus)
  case incompleteIdentity
  case invalidSignatureLength(Int)
  case invalidDigestLength(Int)
  case accessControlCreation(CFError?)
}

private struct RawSHA256Digest: Digest {
  static let byteCount = 32

  let bytes: [UInt8]

  init(data: Data) throws {
    let array = Array(data)
    guard array.count == Self.byteCount else {
      throw SigningPluginError.invalidDigestLength(array.count)
    }
    bytes = array
  }

  var description: String {
    bytes.map { String(format: "%02x", $0) }.joined()
  }

  func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    try bytes.withUnsafeBytes(body)
  }
}
