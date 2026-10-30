import FlowattC
import Foundation

public enum PowerEvents {
  private final class Handler: Sendable {
    let action: @Sendable () -> Void
    init(_ action: @escaping @Sendable () -> Void) { self.action = action }
  }
  /// Install once from the helper main thread. Handler lives for the process lifetime.
  public static func install(_ action: @escaping @Sendable () -> Void) throws {
    let context = Unmanaged.passRetained(Handler(action)).toOpaque()
    let result = fw_observe_power(
      { context in
        guard let context else { return }
        Unmanaged<Handler>.fromOpaque(context).takeUnretainedValue().action()
      }, context)
    if result != 0 {
      Unmanaged<Handler>.fromOpaque(context).release()
      throw HardwareError("无法监听系统休眠，helper 拒绝启用风扇控制")
    }
  }
}
