import FlowattCore
import FlowattShared
import Foundation
import ServiceManagement
import Testing

@testable import Flowatt

@MainActor private final class Registration: HelperRegistrationService {
  var status = SMAppService.Status.enabled
  func register() throws { status = .enabled }
  func unregister() async throws { status = .notRegistered }
}

private final class LocalEndpoint: NSObject, NSXPCListenerDelegate, FlowattHelperProtocol {
  let response: String
  private let lock = NSLock()
  private var clients: [NSXPCConnection] = []
  init(response: String) { self.response = response }
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection)
    -> Bool
  {
    connection.exportedInterface = NSXPCInterface(with: FlowattHelperProtocol.self)
    connection.exportedObject = self
    lock.withLock { clients.append(connection) }
    connection.resume()
    return true
  }
  func close() {
    lock.withLock {
      for client in clients { client.invalidate() }
      clients.removeAll()
    }
  }
  func requestMaximum(
    leaseSeconds: Double, durationSeconds: Double, renewing: Bool,
    reply: @escaping @Sendable (String) -> Void
  ) {
    Issue.record("Removal or status query sent a maximum request")
    reply(response)
  }
  func restoreAutomatic(reply: @escaping @Sendable (String) -> Void) { reply(response) }
  func readStatus(reply: @escaping @Sendable (String) -> Void) { reply(response) }
}

@MainActor private struct LocalHelper {
  let registration = Registration()
  let listener = NSXPCListener.anonymous()
  let endpoint: LocalEndpoint
  let client: HelperClient
  init(response: String) {
    endpoint = LocalEndpoint(response: response)
    client = HelperClient(service: registration) { [listener] in
      NSXPCConnection(listenerEndpoint: listener.endpoint)
    }
    listener.delegate = endpoint
    listener.resume()
  }
  func close() {
    client.disconnect()
    listener.invalidate()
    endpoint.close()
  }
}

@Test @MainActor func unavailableHelperReturnsXPCErrorWithoutCrashing() async {
  // This unregistered, unprivileged service exercises Foundation's real background XPC error
  // callback without connecting to the installed helper or writing to hardware.
  let name = "io.flowatt.tests.unavailable.\(UUID().uuidString)"
  let connection = NSXPCConnection(machServiceName: name)
  connection.remoteObjectInterface = NSXPCInterface(with: FlowattHelperProtocol.self)
  connection.resume()
  defer { connection.invalidate() }

  do {
    _ = try await HelperClient.sendRequest(on: connection) { $0.readStatus(reply: $1) }
    Issue.record("An unavailable XPC service unexpectedly replied")
  } catch {
    // The three-second timeout is a different error; it must not hide a missing XPC callback.
    #expect((error as NSError).domain == NSCocoaErrorDomain)
  }
}

@Test @MainActor func successfulXPCReplyCancelsItsScheduledDeadline() async throws {
  let helper = LocalHelper(response: "reply")
  defer { helper.close() }
  let connection = try helper.client.connect()
  var timeout: DispatchWorkItem?
  let response = try await HelperClient.sendRequest(
    on: connection, scheduleTimeout: { timeout = $0 }, { $0.readStatus(reply: $1) })
  #expect(response == "reply")
  #expect(timeout?.isCancelled == true)
  timeout?.perform()
}

@Test @MainActor func xpcTimeoutWinsOnceAndIgnoresALateReply() async throws {
  let helper = LocalHelper(response: "")
  defer { helper.close() }
  let connection = try helper.client.connect()
  var timeout: DispatchWorkItem?
  var lateReply: (@Sendable (String) -> Void)?
  await #expect(throws: HelperConnectionError.timedOut) {
    try await HelperClient.sendRequest(
      on: connection, scheduleTimeout: { timeout = $0 },
      { _, reply in
        lateReply = reply
        timeout?.perform()
      })
  }
  #expect(timeout?.isCancelled == true)
  let reply = try #require(lateReply)
  reply("late reply")
}

@Test(arguments: [true, false]) @MainActor
func connectionEndedDiscardsOnlyTheMatchingCachedConnection(interrupted: Bool) async throws {
  let helper = LocalHelper(response: "")
  defer { helper.close() }
  let original = try helper.client.connect()
  let ended = try #require(
    interrupted ? original.interruptionHandler : original.invalidationHandler)
  ended()
  await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() }
  }
  let replacement = try helper.client.connect()
  #expect(replacement !== original)
  ended()
  await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() }
  }
  #expect(try helper.client.connect() === replacement)
}

@Test(arguments: [true, false]) @MainActor
func unreachableXPCServiceCanOnlyBeRemovedFromIdle(allowUnreachable: Bool) async throws {
  let registration = Registration()
  let helper = HelperClient(service: registration) {
    NSXPCConnection(machServiceName: "io.flowatt.tests.unavailable.\(UUID().uuidString)")
  }
  if allowUnreachable {
    guard case .unreachable = try await helper.unregister(allowUnreachable: true) else {
      Issue.record("Removal reported a verified restoration for an unavailable service")
      return
    }
    #expect(registration.status == .notRegistered)
  } else {
    await #expect(throws: CocoaError.self) { try await helper.unregister(allowUnreachable: false) }
    #expect(registration.status == .enabled)
  }
}

@Test(arguments: [true, false]) @MainActor
func incompatibleVersionWithUnknownStatusShapeCanOnlyBeRemovedFromIdle(allowUnreachable: Bool)
  async throws
{
  let helper = LocalHelper(response: #"{"version":99,"phase":"unknown"}"#)
  defer { helper.close() }
  if allowUnreachable {
    guard case .unreachable = try await helper.client.unregister(allowUnreachable: true) else {
      Issue.record("Incompatible helper returned a confirmed restoration")
      return
    }
    #expect(helper.registration.status == .notRegistered)
  } else {
    await #expect(throws: HelperConnectionError.incompatibleVersion) {
      try await helper.client.unregister(allowUnreachable: false)
    }
    #expect(helper.registration.status == .enabled)
  }
}

@Test(arguments: [FanPhase.maximum, .restoring, .failed, .enabling]) @MainActor
func reachableNonAutomaticReplyAlwaysBlocksRemoval(phase: FanPhase) async throws {
  var state = FanControlStatus()
  state.phase = phase
  let helper = LocalHelper(
    response: String(decoding: try JSONEncoder().encode(state), as: UTF8.self))
  defer { helper.close() }
  await #expect(throws: UnconfirmedFanRestore.self) {
    try await helper.client.unregister(allowUnreachable: true)
  }
  #expect(helper.registration.status == .enabled)
}

@Test @MainActor func malformedCurrentProtocolReplyBlocksRemoval() async {
  let helper = LocalHelper(response: #"{"version":2}"#)
  defer { helper.close() }
  await #expect(throws: DecodingError.self) {
    try await helper.client.unregister(allowUnreachable: true)
  }
  #expect(helper.registration.status == .enabled)
}

@Test @MainActor func legacyVerifiedRestorationAllowsRemovalEvenWhenPreviouslyForced() async throws
{
  var state = FanControlStatus()
  state.version = 1
  let helper = LocalHelper(
    response: String(decoding: try JSONEncoder().encode(state), as: UTF8.self))
  defer { helper.close() }
  guard case .restored(let status) = try await helper.client.unregister(allowUnreachable: false)
  else {
    Issue.record("Expected a verified restoration from the legacy helper")
    return
  }
  #expect(status.isAutomatic)
  #expect(helper.registration.status == .notRegistered)
}
