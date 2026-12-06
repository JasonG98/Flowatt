import FlowattC
import FlowattCore
import Foundation
import SystemConfiguration

public protocol NetCounterSource: Sendable {
  func counters() throws -> [InterfaceCounter]
  func names() -> [String: String]
}
extension NetCounterSource {
  public func names() -> [String: String] { [:] }
}
public struct NetworkSource: NetCounterSource {
  public init() {}
  public func counters() throws -> [InterfaceCounter] {
    var pointer: UnsafeMutablePointer<FWNetCounter>?
    var count = 0
    let result = fw_net_counters(&pointer, &count)
    guard result == 0 else { throw HardwareError("网络计数读取失败：\(result)") }
    guard let pointer else { return [] }
    defer { fw_net_free(pointer) }
    return UnsafeBufferPointer(start: pointer, count: count).compactMap { item in
      var item = item
      let name = withUnsafeBytes(of: &item.name) {
        String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
      }
      guard name.hasPrefix("en") else { return nil }
      return InterfaceCounter(
        name: name, received: item.received, sent: item.sent, isUp: item.is_up != 0)
    }
  }
  public func names() -> [String: String] {
    guard let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] else { return [:] }
    var names: [String: String] = [:]
    for interface in interfaces {
      if let bsd = SCNetworkInterfaceGetBSDName(interface) as String?, bsd.hasPrefix("en") {
        names[bsd] = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String? ?? bsd
      }
    }
    return names
  }
}
