import FlowattShared
import Foundation
import os

private nonisolated let localSignerLogger = Logger(
  subsystem: FlowattIdentity.app, category: "local-signing")

/// Runs the bundled signing script against the installed app. The script creates a local
/// self-signed identity and re-signs the bundle in place; the private key stays in the user's
/// keychain and never reaches the repository or CI.
nonisolated enum LocalAppSigner {
  struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
  }

  /// Signing rewrites the running binary, so the app must relaunch afterwards for
  /// `SecCodeCopySelf` to report the new certificate.
  static func signInstalledApp() throws {
    let bundlePath = Bundle.main.bundleURL.path
    guard let script = Bundle.main.url(forResource: "local_sign_app", withExtension: "sh") else {
      throw Failure(message: "找不到签名脚本。请用 ./script/build_and_run.sh 重新构建。")
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [script.path, bundlePath]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = output
    do {
      try process.run()
    } catch {
      throw Failure(message: "无法启动签名脚本：\(error.localizedDescription)")
    }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      let text = String(data: data, encoding: .utf8) ?? ""
      localSignerLogger.error("Local signing failed: \(text)")
      throw Failure(message: "签名失败：\(text.trimmingCharacters(in: .whitespacesAndNewlines))")
    }
  }
}
