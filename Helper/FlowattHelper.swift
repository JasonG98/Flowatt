import Darwin
import Dispatch
import FlowattCore
import FlowattPlatform
import FlowattShared
import Foundation
import os

private let logger = Logger(subsystem: FlowattIdentity.helper, category: "lifecycle")

/// The lifetime flag is locked because XPC callbacks can race with actor messages.
final class HelperSession: NSObject, FlowattHelperProtocol, @unchecked Sendable {
  let owner = UUID()
  let controller: FanController
  private let lock = NSLock()
  private var connected = true
  init(controller: FanController) { self.controller = controller }
  func requestMaximum(
    leaseSeconds: Double, durationSeconds: Double, renewing: Bool,
    reply: @escaping @Sendable (String) -> Void
  ) {
    Task {
      let state = await controller.requestMaximum(
        owner: owner, lease: leaseSeconds, duration: durationSeconds,
        now: ProcessInfo.processInfo.systemUptime, renewing: renewing,
        connectionIsValid: { [self] in isConnected })
      reply(Self.encode(state))
    }
  }
  var isConnected: Bool { lock.withLock { connected } }
  func close() { lock.withLock { connected = false } }
  func restoreAutomatic(reply: @escaping @Sendable (String) -> Void) {
    Task { reply(Self.encode(await controller.restoreAutomatic())) }
  }
  func readStatus(reply: @escaping @Sendable (String) -> Void) {
    Task { reply(Self.encode(await controller.readStatus())) }
  }
  private static func encode(_ state: FanControlStatus) -> String {
    String(data: (try? JSONEncoder().encode(state)) ?? Data(), encoding: .utf8) ?? ""
  }
}

/// The connection registry is protected by lock; the controller is an actor.
final class HelperListener: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
  let controller: FanController
  private let lock = NSLock()
  private var connections: [UUID: (connection: NSXPCConnection, session: HelperSession)] = [:]
  init(controller: FanController) { self.controller = controller }
  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection)
    -> Bool
  {
    let session = HelperSession(controller: controller)
    let id = session.owner
    connection.exportedInterface = NSXPCInterface(with: FlowattHelperProtocol.self)
    connection.exportedObject = session
    connection.invalidationHandler = { [weak self, controller] in
      session.close()
      self?.remove(id)
      Task { await controller.disconnected(owner: id) }
    }
    connection.interruptionHandler = { [weak connection, controller] in
      session.close()
      connection?.invalidate()
      Task { await controller.disconnected(owner: id) }
    }
    lock.withLock { connections[id] = (connection, session) }
    connection.resume()
    return true
  }
  private func remove(_ id: UUID) { _ = lock.withLock { connections.removeValue(forKey: id) } }
  func invalidateConnections() {
    let active = lock.withLock {
      let active = Array(connections.values)
      connections.removeAll()
      return active
    }
    for item in active {
      item.session.close()
      item.connection.invalidate()
    }
  }
}

@main struct FlowattHelper {
  static func main() {
    guard geteuid() == 0 else {
      fputs("FlowattHelper must be launched by SMAppService.\n", stderr)
      exit(1)
    }
    do {
      let requirement = try SigningPolicy.peerRequirement(identifier: FlowattIdentity.app)
      let hardware = FanSMCHardware()
      // Recover a previous helper crash before accepting any requests.
      try hardware.restoreAutomatic()
      let controller = FanController(hardware: hardware)
      let delegate = HelperListener(controller: controller)
      try PowerEvents.install {
        // Revoke session lifetimes before enqueuing restoration, so delayed RPCs cannot re-enable after wake.
        delegate.invalidateConnections()
        Task { _ = await controller.restoreAutomatic() }
      }
      let listener = NSXPCListener(machServiceName: FlowattIdentity.helper)
      listener.setConnectionCodeSigningRequirement(requirement)
      listener.delegate = delegate

      let watchdog = Task {
        while !Task.isCancelled {
          _ = await controller.tick(now: ProcessInfo.processInfo.systemUptime)
          try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(100))
        }
      }
      let signals = [SIGTERM, SIGINT].map { signalNumber -> DispatchSourceSignal in
        signal(signalNumber, SIG_IGN)
        let source = DispatchSource.makeSignalSource(
          signal: signalNumber, queue: .global(qos: .utility))
        source.setEventHandler {
          delegate.invalidateConnections()
          Task {
            for _ in 0..<5 {
              let state = await controller.restoreAutomatic()
              if state.phase == .automatic { exit(0) }
              try? await Task.sleep(for: .milliseconds(200))
            }
            logger.fault("Automatic fan mode was not confirmed before helper termination")
            exit(1)  // launchd restarts and retries restoration at startup.
          }
        }
        source.resume()
        return source
      }
      listener.resume()
      logger.info("Helper ready with certificate-pinned client authentication")
      withExtendedLifetime((delegate, signals, watchdog)) { CFRunLoopRun() }
    } catch {
      logger.error("Helper refused startup: \(error.localizedDescription, privacy: .public)")
      exit(1)
    }
  }
}
