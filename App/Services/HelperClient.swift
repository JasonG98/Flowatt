import FlowattCore
import FlowattPlatform
import FlowattShared
import Foundation
import ServiceManagement

/// XPC and timeout callbacks may race. NSLock guarantees exactly one continuation resume.
private nonisolated final class ReplyGate: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<String, any Error>?
  init(_ continuation: CheckedContinuation<String, any Error>) { self.continuation = continuation }
  nonisolated func complete(_ result: Result<String, any Error>) {
    let pending = lock.withLock {
      let value = continuation
      continuation = nil
      return value
    }
    pending?.resume(with: result)
  }

  /// Foundation invokes this handler on an XPC queue, not necessarily on MainActor.
  /// Construct it outside actor isolation because the Objective-C API does not declare it Sendable.
  nonisolated func errorHandler() -> @Sendable (any Error) -> Void {
    { [self] error in complete(.failure(error)) }
  }
}

/// Reads SMAppService status off the main thread. Only the Sendable raw value crosses back to
/// MainActor; the enum is reconstructed there.
enum ServiceStatusProbe {
  @concurrent nonisolated static func loginItemRawStatus() async -> Int {
    SMAppService.mainApp.status.rawValue
  }
  @concurrent nonisolated static func helperRawStatus() async -> Int {
    SMAppService.daemon(plistName: FlowattIdentity.daemonPlist).status.rawValue
  }
}

extension SMAppService.Status {
  /// Only known statuses may be applied; an unknown raw value must leave the last known state
  /// untouched instead of corrupting the switch.
  init?(knownRawValue: Int) {
    guard let status = Self(rawValue: knownRawValue) else { return nil }
    switch status {
    case .notRegistered, .enabled, .requiresApproval, .notFound: self = status
    default: return nil
    }
  }
}

protocol FanHelperClient: AnyObject {
  var registrationStatus: SMAppService.Status { get }
  var hasCertificate: Bool { get }
  func register() throws
  func unregister() async throws
  func openSettings()
  func requestMaximum(duration: Double) async throws -> FanControlStatus
  func renewMaximum(duration: Double) async throws -> FanControlStatus
  func restore() async throws -> FanControlStatus
  func status() async throws -> FanControlStatus
  func disconnect()
}

final class HelperClient: FanHelperClient {
  private var connection: NSXPCConnection?
  let service = SMAppService.daemon(plistName: FlowattIdentity.daemonPlist)
  let hasCertificate =
    (try? SigningPolicy.peerRequirement(identifier: FlowattIdentity.helper)) != nil
  var registrationStatus: SMAppService.Status { service.status }
  func openSettings() { SMAppService.openSystemSettingsLoginItems() }
  func register() throws {
    _ = try SigningPolicy.peerRequirement(identifier: FlowattIdentity.helper)
    if service.status == .notRegistered || service.status == .notFound { try service.register() }
  }
  func unregister() async throws {
    if service.status == .enabled {
      let state = try await restore()
      guard state.phase == .automatic else { throw HardwareError("尚未确认系统自动模式，助手将继续尝试恢复。") }
    }
    disconnect()
    try await service.unregister()
  }
  func requestMaximum(duration: Double) async throws -> FanControlStatus {
    // Diagnose an old helper before sending a selector it cannot understand.
    _ = try await status()
    try Task.checkCancellation()
    return try await maximum(duration: duration, renewing: false)
  }
  func renewMaximum(duration: Double) async throws -> FanControlStatus {
    try await maximum(duration: duration, renewing: true)
  }
  private func maximum(duration: Double, renewing: Bool) async throws -> FanControlStatus {
    try await request {
      $0.requestMaximum(leaseSeconds: 15, durationSeconds: duration, renewing: renewing, reply: $1)
    }
  }
  func restore() async throws -> FanControlStatus {
    // v1 has the same restore RPC and status shape. Permit safe removal during an upgrade.
    try await request(allowLegacyRestore: true) { $0.restoreAutomatic(reply: $1) }
  }
  func status() async throws -> FanControlStatus { try await request { $0.readStatus(reply: $1) } }
  func disconnect() {
    connection?.invalidate()
    connection = nil
  }

  private func connect() throws -> NSXPCConnection {
    if let connection { return connection }
    let requirement = try SigningPolicy.peerRequirement(identifier: FlowattIdentity.helper)
    guard service.status == .enabled else { throw HardwareError("风扇控制助手尚未获得系统批准") }
    let new = NSXPCConnection(machServiceName: FlowattIdentity.helper, options: .privileged)
    new.remoteObjectInterface = NSXPCInterface(with: FlowattHelperProtocol.self)
    new.setCodeSigningRequirement(requirement)
    new.resume()
    connection = new
    return new
  }
  private func request(
    allowLegacyRestore: Bool = false,
    _ action: (any FlowattHelperProtocol, @escaping @Sendable (String) -> Void) -> Void
  ) async throws -> FanControlStatus {
    let activeConnection = try connect()
    do {
      let json = try await Self.sendRequest(on: activeConnection, action)
      let status = try JSONDecoder().decode(FanControlStatus.self, from: Data(json.utf8))
      guard status.version == 2 || (allowLegacyRestore && status.version == 1) else {
        throw HardwareError("风扇助手版本不匹配，请移除旧助手并重新授权")
      }
      return status
    } catch {
      if connection === activeConnection { disconnect() }
      throw error
    }
  }

  /// Performs one request on an already configured connection.
  static func sendRequest(
    on connection: NSXPCConnection,
    _ action: (any FlowattHelperProtocol, @escaping @Sendable (String) -> Void) -> Void
  ) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
      let gate = ReplyGate(continuation)
      let proxy =
        connection.remoteObjectProxyWithErrorHandler(gate.errorHandler())
        as? any FlowattHelperProtocol
      guard let proxy else {
        gate.complete(.failure(HardwareError("无法连接风扇助手")))
        return
      }
      action(proxy) { gate.complete(.success($0)) }
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) {
        gate.complete(.failure(HardwareError("风扇助手响应超时；已停止续租")))
      }
    }
  }
}
