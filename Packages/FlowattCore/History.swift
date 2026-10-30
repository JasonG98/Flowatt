import Foundation

public struct RingBuffer<Element: Sendable>: Sendable {
  private var storage: [Element?]
  private var next = 0
  public private(set) var count = 0
  public init(capacity: Int) {
    precondition(capacity > 0)
    storage = Array(repeating: nil, count: capacity)
  }
  public mutating func append(_ value: Element) {
    storage[next] = value
    next = (next + 1) % storage.count
    count = min(count + 1, storage.count)
  }
  public var elements: [Element] {
    let start = count == storage.count ? next : 0
    return (0..<count).compactMap { storage[(start + $0) % storage.count] }
  }
  public mutating func removeAll() {
    storage = Array(repeating: nil, count: storage.count)
    next = 0
    count = 0
  }
}

public struct HistoryPoint: Identifiable, Sendable {
  public var id: Date { date }
  public let date: Date
  public let first: Double
  public let second: Double
  public init(date: Date = .now, first: Double, second: Double = 0) {
    self.date = date
    self.first = first
    self.second = second
  }
}
