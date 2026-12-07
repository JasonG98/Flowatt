import CryptoKit
import Foundation
import Security

public enum SigningPolicy {
  /// Pin the peer to this executable's leaf certificate and the expected identifier.
  /// Supports a local code-signing certificate without trusting arbitrary bundle IDs.
  public static func peerRequirement(identifier: String) throws -> String {
    guard !identifier.isEmpty,
      identifier.utf8.allSatisfy({
        $0 == 45 || $0 == 46 || (48...57).contains($0) || (65...90).contains($0)
          || (97...122).contains($0)
      })
    else {
      throw HardwareError("无效的签名标识")
    }
    var code: SecCode?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code else {
      throw HardwareError("无法读取自身签名")
    }
    var information: CFDictionary?
    var staticCode: SecStaticCode?
    guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
      SecCodeCopySigningInformation(
        staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
      let info = information as? [String: Any],
      let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate],
      let certificate = certificates.first
    else {
      throw HardwareError("当前为临时签名构建。风扇控制需要使用本地自签名证书重新构建。")
    }
    let hash = Insecure.SHA1.hash(data: SecCertificateCopyData(certificate) as Data).map {
      String(format: "%02x", $0)
    }.joined()
    let requirement = "identifier \"\(identifier)\" and certificate leaf = H\"\(hash)\""
    var compiled: SecRequirement?
    guard SecRequirementCreateWithString(requirement as CFString, [], &compiled) == errSecSuccess
    else {
      throw HardwareError("无法创建签名约束")
    }
    return requirement
  }
}
