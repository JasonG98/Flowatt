import Foundation

public protocol FanHardware: Sendable {
  func fans() throws -> [FanSample]
  func attemptMaximum() throws
  func verifyMaximum() throws -> Bool
  func restoreAutomatic() throws
}

public enum UnsupportedFanHardware: LocalizedError {
  case noFans, unsupportedInterface

  public var errorDescription: String? {
    switch self {
    case .noFans: "此机型没有风扇"
    case .unsupportedInterface: "此机型的风扇接口不支持写入"
    }
  }
}

public enum FanPhase: String, Sendable, Codable {
  case automatic, enabling, maximum, restoring, failed
}

public struct FanControlStatus: Sendable, Codable {
  public var version = 2
  public var phase: FanPhase = .automatic
  public var message = "系统自动"
  public var remainingSeconds: Int?
  public init() {}
  public var isAutomatic: Bool { phase == .automatic }
  public var isForced: Bool { phase == .maximum || phase == .enabling || phase == .restoring }
}

/// All hardware writes, ownership changes, and watchdog ticks are serialized here.
/// Hardware methods perform bounded synchronous I/O, never sleep or call this actor back.
public actor FanController {
  private let hardware: any FanHardware
  private let nextWatchdogTick: (@Sendable () async -> Double)?
  private let phaseChanged: @Sendable (FanControlStatus) -> Void
  private var watchdog: Task<Void, Never>?
  private var status = FanControlStatus() {
    didSet {
      if oldValue.phase != status.phase { phaseChanged(status) }
      guard oldValue.isForced != status.isForced else { return }
      if status.isForced, let nextWatchdogTick {
        watchdog = Task {
          while !Task.isCancelled {
            let now = await nextWatchdogTick()
            guard !Task.isCancelled else { return }
            _ = tick(now: now)
          }
        }
      } else {
        watchdog?.cancel()
        watchdog = nil
      }
    }
  }
  private var owner: UUID?
  private var ownerIsConnected: @Sendable () -> Bool = { false }
  private var leaseDeadline = 0.0
  private var stopDeadline: Double?
  private var beganAt = 0.0
  private var enabledAt = 0.0
  private var restorationMessage: String?
  public init(
    hardware: any FanHardware,
    nextWatchdogTick: (@Sendable () async -> Double)? = nil,
    phaseChanged: @escaping @Sendable (FanControlStatus) -> Void = { _ in }
  ) {
    self.hardware = hardware
    self.nextWatchdogTick = nextWatchdogTick
    self.phaseChanged = phaseChanged
  }

  public func requestMaximum(
    owner newOwner: UUID, lease: Double, duration: Double, now: Double, renewing: Bool = false,
    connectionIsValid: @escaping @Sendable () -> Bool = { true }
  ) -> FanControlStatus {
    guard connectionIsValid() else { return status }
    // A delayed renewal must never become a new request after watchdog recovery.
    if renewing && owner != newOwner { return status }
    guard lease.isFinite, duration.isFinite, now.isFinite,
      (1...15).contains(lease), [0.0, 900, 1800, 3600].contains(duration)
    else {
      var rejected = status
      rejected.message = "无效的风扇租约"
      return rejected
    }
    guard owner == nil || owner == newOwner else {
      var rejected = status
      rejected.message = "另一个 Flowatt 连接正在控制风扇"
      return rejected
    }
    guard status.phase != .restoring else { return status }
    if owner != nil && (now >= leaseDeadline || stopDeadline.map({ now >= $0 }) == true) {
      restore(reason: nil)
      return status
    }
    if owner == nil {
      owner = newOwner
      beganAt = now
      stopDeadline = duration > 0 ? now + duration : nil
      ownerIsConnected = connectionIsValid
      status.message = "正在启用最大转速…"
      status.phase = .enabling
    }
    leaseDeadline = now + lease
    return status
  }

  public func tick(now: Double) -> FanControlStatus {
    if status.phase == .restoring {
      restore(reason: restorationMessage)
      return status
    }
    guard owner != nil else { return status }
    if !ownerIsConnected() || now >= leaseDeadline || stopDeadline.map({ now >= $0 }) == true {
      restore(reason: nil)
      return status
    }
    status.remainingSeconds = stopDeadline.map { max(0, Int($0 - now)) }
    do {
      switch status.phase {
      case .enabling:
        if now - beganAt >= 10 {
          restore(reason: "此机型或系统拒绝风扇控制")
          break
        }
        do { try hardware.attemptMaximum() } catch let error as UnsupportedFanHardware {
          restore(reason: error.localizedDescription)
          break
        } catch {
          // A partial mode change is covered by the same 10 s deadline and lease.
          status.message = "正在等待系统允许风扇控制…"
          break
        }
        if try hardware.verifyMaximum() {
          enabledAt = now
          status.message = "最大风扇转速"
          status.phase = .maximum
        }
      case .maximum:
        guard try hardware.verifyMaximum() else {
          restore(reason: "系统已收回风扇控制")
          break
        }
        if now - enabledAt >= 20 {
          let fans = try hardware.fans()
          if fans.isEmpty || fans.contains(where: { $0.current < $0.maximum * 0.8 }) {
            restore(reason: "系统限制了风扇转速，已请求恢复自动")
          }
        }
      default: break
      }
    } catch { restore(reason: "风扇读取失败：\(error.localizedDescription)") }
    return status
  }

  public func restoreAutomatic(reason: String? = nil) -> FanControlStatus {
    restore(reason: reason)
    return status
  }
  public func restoreIfActive() -> FanControlStatus {
    if owner != nil || status.phase == .restoring { restore(reason: restorationMessage) }
    return status
  }
  public func disconnected(owner id: UUID) {
    if owner == id { restore(reason: restorationMessage) }
  }
  public func readStatus() -> FanControlStatus { status }

  private func restore(reason: String?) {
    restorationMessage = reason
    status.remainingSeconds = nil
    do {
      try hardware.restoreAutomatic()
      owner = nil
      stopDeadline = nil
      ownerIsConnected = { false }
      status.message = reason ?? "系统自动"
      status.phase = reason == nil ? .automatic : .failed
      restorationMessage = nil
    } catch {
      let unconfirmed = "恢复自动尚未确认，正在重试：\(error.localizedDescription)"
      status.message = reason.map { "\($0)；\(unconfirmed)" } ?? unconfirmed
      status.phase = .restoring
      // Retain ownership and keep retrying even after the lease expires.
    }
  }
}
