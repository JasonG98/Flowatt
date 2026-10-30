import Foundation

public enum FlowattIdentity {
  public static let app = "io.flowatt.app"
  public static let helper = "io.flowatt.helper"
  public static let daemonPlist = "io.flowatt.helper.plist"
}

@objc public protocol FlowattHelperProtocol {
  func requestMaximum(
    leaseSeconds: Double, durationSeconds: Double, renewing: Bool,
    reply: @escaping @Sendable (String) -> Void)
  func restoreAutomatic(reply: @escaping @Sendable (String) -> Void)
  func readStatus(reply: @escaping @Sendable (String) -> Void)
}
