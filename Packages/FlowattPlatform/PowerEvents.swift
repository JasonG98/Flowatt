import FlowattC
import Foundation
import os

public final class PowerEvents {
  public typealias Action = @Sendable (@escaping @Sendable () -> Void) -> Void

  final class Handler: Sendable {
    let action: Action
    init(_ action: @escaping Action) { self.action = action }

    func deliver(
      acknowledge: (@Sendable () -> Void)?,
      scheduleTimeout: (@escaping @Sendable () -> Void) -> Void = {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2, execute: $0)
      }
    ) {
      guard let acknowledge else {
        action({})
        return
      }
      let pending = OSAllocatedUnfairLock(initialState: true)
      let finish: @Sendable () -> Void = {
        let first = pending.withLock { wasPending in
          defer { wasPending = false }
          return wasPending
        }
        if first { acknowledge() }
      }
      scheduleTimeout(finish)
      action(finish)
    }
  }

  @MainActor private static let shared = PowerEvents()
  @MainActor private var installed: Handler?

  /// The observer and its handler live for the lifetime of the helper's main run loop.
  @MainActor public static func install(_ action: @escaping Action) throws {
    try shared.install(action, observe: fw_observe_power)
  }

  @MainActor func install(
    _ action: @escaping Action, observe: (FWPowerCallback?, UnsafeMutableRawPointer?) -> Int32
  ) throws {
    guard installed == nil else { throw HardwareError("系统休眠监听已安装") }
    let handler = Handler(action)
    let result = observe(
      { context, port, notificationID in
        guard let context else { return }
        let handler = Unmanaged<Handler>.fromOpaque(context).takeUnretainedValue()
        if port == 0 {
          handler.deliver(acknowledge: nil)
        } else {
          handler.deliver { fw_allow_power_change(port, notificationID) }
        }
      }, Unmanaged.passUnretained(handler).toOpaque())
    guard result == 0 else {
      throw HardwareError("无法监听系统休眠，helper 拒绝启用风扇控制")
    }
    installed = handler
  }
}
