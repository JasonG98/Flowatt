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
      let controller = FanController(
        hardware: FanSMCHardware(),
        nextWatchdogTick: {
          try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(100))
          return ProcessInfo.processInfo.systemUptime
        },
        phaseChanged: { state in
          if state.phase == .failed || state.phase == .restoring {
            logger.error(
              "Fan control \(state.phase.rawValue, privacy: .public): \(state.message, privacy: .private)"
            )
          } else {
            logger.info("Fan control \(state.phase.rawValue, privacy: .public)")
          }
        })
      let delegate = HelperListener(controller: controller)
      try PowerEvents.install { acknowledge in
        // Revoke session lifetimes before enqueuing restoration, so delayed RPCs cannot re-enable after wake.
        delegate.invalidateConnections()
        Task {
          let state = await controller.restoreIfActive()
          // Leave the bounded sleep deadline available for watchdog retries after a failed restore.
          if state.phase != .restoring { acknowledge() }
        }
      }
      let listener = NSXPCListener(machServiceName: FlowattIdentity.helper)
      listener.setConnectionCodeSigningRequirement(requirement)
      listener.delegate = delegate

      Task {
        _ = await controller.restoreAutomatic()
        listener.resume()
        logger.info("Helper ready with certificate-pinned client authentication")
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
              // A clean stop leaves the service available on demand.
              if state.isAutomatic { exit(0) }
              try? await Task.sleep(for: .milliseconds(200))
            }
            logger.fault("Automatic fan mode was not confirmed before helper termination")
            exit(1)  // Ask launchd to retry unconfirmed restoration while the job is loaded.
          }
        }
        source.resume()
        return source
      }
      withExtendedLifetime((listener, delegate, signals)) { CFRunLoopRun() }
    } catch {
      logger.error("Helper refused startup: \(error.localizedDescription, privacy: .private)")
      exit(1)
    }
  }
}
