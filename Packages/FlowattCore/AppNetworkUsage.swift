import Foundation

// MARK: - Per-process network counters
//
// macOS has no public per-process network counter API: `proc_pid_rusage` only exposes disk IO.
// The only practical source is `/usr/bin/nettop` in one-shot logging mode, which prints the
// cumulative byte counters of every process that owns a socket. This file holds the pure part:
// CSV parsing, snapshot diffing and grouping into applications. Nothing here touches AppKit or
// spawns processes, so it is fully unit-testable.

public struct ProcessNetworkSample: Sendable, Equatable {
  public let pid: Int32
  public let name: String
  public let bytesReceived: UInt64
  public let bytesSent: UInt64

  public init(pid: Int32, name: String, bytesReceived: UInt64, bytesSent: UInt64) {
    self.pid = pid
    self.name = name
    self.bytesReceived = bytesReceived
    self.bytesSent = bytesSent
  }
}

public enum ProcessNetworkCSV {
  /// Parses `nettop -P -n -x -c -t external -L 1 -s 1 -J bytes_in,bytes_out` output.
  ///
  /// Each row is `name.pid,bytes_in,bytes_out,`; the first line is a header and is skipped
  /// because its byte fields are not numeric. The process name may contain dots, so the pid is
  /// parsed from the last dot and the byte fields are split from the right to tolerate commas.
  public static func parse(_ text: String) -> [ProcessNetworkSample] {
    var samples: [ProcessNetworkSample] = []
    for rawLine in text.split(whereSeparator: \.isNewline) {
      var line = String(rawLine)
      guard !line.isEmpty else { continue }
      if line.hasSuffix(",") { line.removeLast() }
      guard let outSeparator = line.lastIndex(of: ",") else { continue }
      let outText = line[line.index(after: outSeparator)...]
      let head = line[..<outSeparator]
      guard let inSeparator = head.lastIndex(of: ",") else { continue }
      let inText = head[head.index(after: inSeparator)...]
      let identity = String(head[..<inSeparator])
      guard let bytesSent = UInt64(outText), let bytesReceived = UInt64(inText) else { continue }
      guard let dot = identity.lastIndex(of: ".") else { continue }
      guard let pid = Int32(identity[identity.index(after: dot)...]), pid > 0 else { continue }
      let name = String(identity[..<dot])
      samples.append(
        ProcessNetworkSample(
          pid: pid, name: name, bytesReceived: bytesReceived, bytesSent: bytesSent))
    }
    return samples
  }
}

public struct ProcessNetworkRate: Sendable, Equatable {
  public let pid: Int32
  public let name: String
  public let download: Double
  public let upload: Double

  public init(pid: Int32, name: String, download: Double, upload: Double) {
    self.pid = pid
    self.name = name
    self.download = download
    self.upload = upload
  }
}

/// Turns cumulative snapshots into per-process rates.
///
/// The first snapshot only establishes a baseline. A pid missing from the previous snapshot
/// (new process) is ignored until its next sample, and a counter that went backwards (process
/// restart) also establishes a new baseline instead of producing a negative rate.
public struct ProcessNetworkTracker: Sendable {
  private var previous: [Int32: ProcessNetworkSample] = [:]
  private var previousTime: TimeInterval?

  public init() {}

  /// False until the first snapshot has been ingested; that snapshot only establishes a baseline.
  public var hasBaseline: Bool { previousTime != nil }

  public mutating func reset() {
    previous = [:]
    previousTime = nil
  }

  public mutating func ingest(
    _ samples: [ProcessNetworkSample], at time: TimeInterval
  ) -> [ProcessNetworkRate] {
    var rates: [ProcessNetworkRate] = []
    if let previousTime, time > previousTime, time - previousTime <= 10 {
      let elapsed = time - previousTime
      for sample in samples {
        guard let old = previous[sample.pid], old.name == sample.name,
          let receivedBytes = RateCalculator.delta(sample.bytesReceived, from: old.bytesReceived),
          let sentBytes = RateCalculator.delta(sample.bytesSent, from: old.bytesSent)
        else { continue }
        let received = Double(receivedBytes) / elapsed
        let sent = Double(sentBytes) / elapsed
        rates.append(
          ProcessNetworkRate(pid: sample.pid, name: sample.name, download: received, upload: sent))
      }
    }
    previous = Dictionary(samples.map { ($0.pid, $0) }, uniquingKeysWith: { _, new in new })
    previousTime = time
    return rates
  }
}

// MARK: - Grouping into applications

public struct AppNetworkIdentity: Sendable, Equatable {
  public let id: String
  public let name: String

  public init(id: String, name: String) {
    self.id = id
    self.name = name
  }
}

public struct AppNetworkUsage: Sendable, Identifiable, Equatable {
  public let identity: AppNetworkIdentity
  public let download: Double
  public let upload: Double

  public var id: String { identity.id }
  public var total: Double { download + upload }

  public init(identity: AppNetworkIdentity, download: Double, upload: Double) {
    self.identity = identity
    self.download = download
    self.upload = upload
  }
}

public enum AppNetworkUsageReducer {
  /// Sums process rates into applications and returns the top `limit` by total bytes.
  ///
  /// Ties are ordered by display name so rows do not swap on every 2 s refresh.
  public static func top(
    _ rates: [ProcessNetworkRate], identities: [Int32: AppNetworkIdentity], limit: Int = 3
  ) -> [AppNetworkUsage] {
    guard limit > 0 else { return [] }
    var totals: [String: (identity: AppNetworkIdentity, download: Double, upload: Double)] = [:]
    for rate in rates {
      let identity =
        identities[rate.pid]
        ?? AppNetworkIdentity(id: "pid-\(rate.pid)", name: rate.name)
      var entry = totals[identity.id] ?? (identity: identity, download: 0, upload: 0)
      entry.download += rate.download
      entry.upload += rate.upload
      totals[identity.id] = entry
    }
    return
      totals.values
      .map {
        AppNetworkUsage(
          identity: $0.identity, download: $0.download, upload: $0.upload)
      }
      .filter { $0.total > 0 }
      .sorted { lhs, rhs in
        if lhs.total != rhs.total { return lhs.total > rhs.total }
        return lhs.identity.name.localizedStandardCompare(rhs.identity.name) == .orderedAscending
      }
      .prefix(limit)
      .map { $0 }
  }
}
