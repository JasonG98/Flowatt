import FlowattCore
import FlowattPlatform
import FlowattShared
import Foundation
import ServiceManagement
import os

private let helperLogger = Logger(subsystem: FlowattIdentity.app, category: "helper-xpc")

nonisolated enum HelperConnectionError: LocalizedError {
  case unavailable, timedOut, incompatibleVersion

  var errorDescription: String? {
    switch self {
    case .unavailable: "无法连接风扇助手"
    case .timedOut: "风扇助手响应超时；已停止续租"
    case .incompatibleVersion: "风扇助手版本不匹配，请移除旧助手并重新授权"
    }
  }
}

nonisolated struct UnconfirmedFanRestore: LocalizedError {
  let status: FanControlStatus
  var errorDescription: String? { "尚未确认系统自动模式，助手将继续尝试恢复。" }
}

nonisolated struct MaximumRequestNotSent: LocalizedError {
  let cause: any Error
  var errorDescription: String? { cause.localizedDescription }
}

enum HelperRemoval {
  case restored(FanControlStatus)
  case unreachable, notEnabled
}

/// XPC and timeout callbacks may race. NSLock guarantees exactly one continuation resume.
private nonisolated final class ReplyGate: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<String, any Error>?
  private var timeout: DispatchWorkItem?
  init(_ continuation: CheckedContinuation<String, any Error>) { self.continuation = continuation }
  func armTimeout(using schedule: (DispatchWorkItem) -> Void) {
    let work = DispatchWorkItem { [self] in complete(.failure(HelperConnectionError.timedOut)) }
    lock.withLock { timeout = work }
    schedule(work)
  }
  nonisolated func complete(_ result: Result<String, any Error>) {
    let pending = lock.withLock {
      let value = continuation
      continuation = nil
      timeout?.cancel()
      timeout = nil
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
  func unregister(allowUnreachable: Bool) async throws -> HelperRemoval
  func openSettings()
  func requestMaximum(duration: Double) async throws -> FanControlStatus
  func renewMaximum(duration: Double) async throws -> FanControlStatus
  func restore() async throws -> FanControlStatus
  func status() async throws -> FanControlStatus
  func disconnect()
}

protocol HelperRegistrationService {
  var status: SMAppService.Status { get }
  func register() throws
  func unregister() async throws
}

extension SMAppService: HelperRegistrationService {}

final class HelperClient: FanHelperClient {
  private var cached: (id: UUID, connection: NSXPCConnection)?
  private let service: any HelperRegistrationService
  private let makeConnection: () throws -> NSXPCConnection
  init(
    service: any HelperRegistrationService = SMAppService.daemon(
      plistName: FlowattIdentity.daemonPlist),
    makeConnection: @escaping () throws -> NSXPCConnection = {
      let requirement = try SigningPolicy.peerRequirement(identifier: FlowattIdentity.helper)
      let connection = NSXPCConnection(
        machServiceName: FlowattIdentity.helper, options: .privileged)
      connection.setCodeSigningRequirement(requirement)
      return connection
    }
  ) {
    self.service = service
    self.makeConnection = makeConnection
  }
  /// Read lazily: the app re-signs and relaunches itself, so a cached value would be stale.
  var hasCertificate: Bool {
    (try? SigningPolicy.peerRequirement(identifier: FlowattIdentity.helper)) != nil
  }
  var registrationStatus: SMAppService.Status { service.status }
  func openSettings() { SMAppService.openSystemSettingsLoginItems() }
  func register() throws {
    _ = try SigningPolicy.peerRequirement(identifier: FlowattIdentity.helper)
    if service.status == .notRegistered || service.status == .notFound { try service.register() }
  }
  func unregister(allowUnreachable: Bool) async throws -> HelperRemoval {
    var result = HelperRemoval.notEnabled
    if service.status == .enabled {
      do {
        let state = try await restore()
        guard state.isAutomatic else { throw UnconfirmedFanRestore(status: state) }
        result = .restored(state)
      } catch  where allowUnreachable && Self.isUnreachable(error) {
        helperLogger.notice("Removing an unreachable helper after an idle session")
        result = .unreachable
      }
    } else if !allowUnreachable {
      throw HardwareError("尚未确认系统自动模式，无法移除助手。")
    }
    try Task.checkCancellation()
    disconnect()
    try await service.unregister()
    return result
  }
  private static func isUnreachable(_ error: any Error) -> Bool {
    if error is HelperConnectionError { return true }
    return (error as? CocoaError)?.isXPCConnectionError == true
  }
  func requestMaximum(duration: Double) async throws -> FanControlStatus {
    // Diagnose an old helper before sending a selector it cannot understand.
    do { _ = try await status() } catch { throw MaximumRequestNotSent(cause: error) }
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
    cached?.connection.invalidate()
    cached = nil
  }

  func connect() throws -> NSXPCConnection {
    if let cached { return cached.connection }
    guard service.status == .enabled else { throw HardwareError("风扇控制助手尚未获得系统批准") }
    let new = try makeConnection()
    new.remoteObjectInterface = NSXPCInterface(with: FlowattHelperProtocol.self)
    let id = UUID()
    let ended: @Sendable () -> Void = { [weak self] in
      DispatchQueue.main.async {
        guard let self, self.cached?.id == id else { return }
        helperLogger.debug("Discarding an interrupted or invalidated helper connection")
        self.disconnect()
      }
    }
    new.invalidationHandler = ended
    new.interruptionHandler = ended
    cached = (id, new)
    new.resume()
    return new
  }
  private func request(
    allowLegacyRestore: Bool = false,
    _ action: (any FlowattHelperProtocol, @escaping @Sendable (String) -> Void) -> Void
  ) async throws -> FanControlStatus {
    let activeConnection = try connect()
    do {
      let json = try await Self.sendRequest(on: activeConnection, action)
      let payload = Data(json.utf8)
      struct Version: Decodable { let version: Int }
      let version = try JSONDecoder().decode(Version.self, from: payload).version
      guard version == 2 || (allowLegacyRestore && version == 1) else {
        throw HelperConnectionError.incompatibleVersion
      }
      return try JSONDecoder().decode(FanControlStatus.self, from: payload)
    } catch {
      helperLogger.error("Helper request failed: \(error.localizedDescription, privacy: .private)")
      if cached?.connection === activeConnection { disconnect() }
      throw error
    }
  }

  /// Performs one request on an already configured connection.
  static func sendRequest(
    on connection: NSXPCConnection,
    scheduleTimeout: (DispatchWorkItem) -> Void = {
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3, execute: $0)
    },
    _ action: (any FlowattHelperProtocol, @escaping @Sendable (String) -> Void) -> Void
  ) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
      let gate = ReplyGate(continuation)
      gate.armTimeout(using: scheduleTimeout)
      let proxy =
        connection.remoteObjectProxyWithErrorHandler(gate.errorHandler())
        as? any FlowattHelperProtocol
      guard let proxy else {
        gate.complete(.failure(HelperConnectionError.unavailable))
        return
      }
      action(proxy) { gate.complete(.success($0)) }
    }
  }
}
