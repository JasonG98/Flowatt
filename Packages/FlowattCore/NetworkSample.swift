import Foundation

public struct InterfaceCounter: Sendable, Codable, Equatable {
  public let name: String
  public let received: UInt64
  public let sent: UInt64
  public let isUp: Bool
  public init(name: String, received: UInt64, sent: UInt64, isUp: Bool = true) {
    self.name = name
    self.received = received
    self.sent = sent
    self.isUp = isUp
  }
}

public struct InterfaceRate: Sendable, Codable, Identifiable {
  public var id: String { name }
  public let name: String
  public let download: Double
  public let upload: Double
  public init(name: String, download: Double, upload: Double) {
    self.name = name
    self.download = download
    self.upload = upload
  }
}

public struct NetworkSample: Sendable, Codable {
  public var interfaces: [InterfaceRate] = []
  public var received: UInt64 = 0
  public var sent: UInt64 = 0
  public var download: Double { interfaces.reduce(0) { $0 + $1.download } }
  public var upload: Double { interfaces.reduce(0) { $0 + $1.upload } }
  public init() {}
}

public struct RateCalculator: Sendable {
  private var previous: [String: InterfaceCounter] = [:]
  private var previousTime: TimeInterval?
  public init() {}

  public mutating func reset() {
    previous = [:]
    previousTime = nil
  }

  public static func delta(_ current: UInt64, from old: UInt64, bits: Int = 64) -> UInt64? {
    guard bits == 32 || bits == 64 else { return nil }
    if bits == 32 && (current > UInt64(UInt32.max) || old > UInt64(UInt32.max)) { return nil }
    if current >= old { return current - old }
    if bits == 32, old > 0xF000_0000, current < 0x1000_0000 {
      return (1 << 32) - old + current
    }
    return nil
  }

  public mutating func sample(_ counters: [InterfaceCounter], at time: TimeInterval)
    -> NetworkSample
  {
    let elapsed = previousTime.map { time - $0 } ?? 0
    var result = NetworkSample()
    for counter in counters where counter.isUp {
      // Saturate totals instead of wrapping when a synthetic/corrupt counter is received.
      result.received = Self.add(result.received, counter.received)
      result.sent = Self.add(result.sent, counter.sent)
      var down = 0.0
      var up = 0.0
      if elapsed > 0, elapsed <= 15, let old = previous[counter.name], old.isUp,
        let rx = Self.delta(counter.received, from: old.received),
        let tx = Self.delta(counter.sent, from: old.sent)
      {
        down = Double(rx) / elapsed
        up = Double(tx) / elapsed
      }
      result.interfaces.append(InterfaceRate(name: counter.name, download: down, upload: up))
    }
    previous = Dictionary(counters.map { ($0.name, $0) }, uniquingKeysWith: { _, new in new })
    previousTime = time
    result.interfaces.sort { $0.name < $1.name }
    return result
  }

  private static func add(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
    let value = lhs.addingReportingOverflow(rhs)
    return value.overflow ? .max : value.partialValue
  }
}
