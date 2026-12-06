import AppKit
import FlowattCore
import FlowattPlatform
import Foundation

/// One row of the "bandwidth usage" block.
struct AppUsageRow {
  let name: String
  let icon: NSImage?
  let download: Double
  let upload: Double
  /// Bar length relative to the first row (0…1).
  let fillFraction: CGFloat
  /// Share of the total window traffic across all apps (0…1), used by the tooltip.
  let share: Double

  var total: Double { download + upload }

  var downloadFraction: CGFloat {
    total > 0 ? CGFloat(download / total) : 0
  }
}

enum AppUsageState {
  case loading
  case ready
  case unavailable
}

/// Samples per-process bandwidth while the merged detail panel is open and groups it into apps.
///
/// The system has no public per-process network counter API, so each sample runs
/// `nettop` once (one-shot logging mode) and diffs the cumulative counters in
/// `ProcessNetworkTracker`. Identity resolution is cached while a process owns a socket.
/// Nothing is persisted and no network request is made.
@MainActor
final class AppNetworkUsageModel {
  /// One pid's resolved host application, kept across samples while the pid is active.
  private struct Resolution {
    let name: String
    let identity: AppNetworkIdentity
    let app: NSRunningApplication?
    var lastActive: ContinuousClock.Instant
  }

  private(set) var rows: [AppUsageRow] = []
  var onUpdate: (() -> Void)?
  var onStateChange: ((AppUsageState) -> Void)?

  private let snapshot: () async -> [ProcessNetworkSample]?
  private var task: Task<Void, Never>?
  private var tracker = ProcessNetworkTracker()
  private var resolutions: [Int32: Resolution] = [:]
  /// Only the shown rows need icons, so they are fetched and cached per application.
  private var icons: [String: NSImage] = [:]

  private static let sampleInterval: Duration = .seconds(2)
  private static let identityIdleLifetime: Duration = .seconds(10)
  /// Back off when nettop cannot run (missing tool, sandbox, …) instead of retrying every 2 s.
  private static let unavailableInterval: Duration = .seconds(30)

  init(
    snapshot: @escaping () async -> [ProcessNetworkSample]? = {
      await ProcessNetworkSource.snapshot()
    }
  ) {
    self.snapshot = snapshot
  }

  func start() {
    guard task == nil else { return }
    clearSamples()
    onStateChange?(.loading)
    onUpdate?()
    task = Task { [weak self] in
      guard let self else { return }
      while !Task.isCancelled {
        let samples = await snapshot()
        guard !Task.isCancelled else { return }
        self.ingest(samples)
        let interval = samples == nil ? Self.unavailableInterval : Self.sampleInterval
        try? await Task.sleep(for: interval)
      }
    }
  }

  func stop() {
    guard let task else { return }
    task.cancel()
    self.task = nil
    clearSamples()
    onUpdate?()
  }

  private func clearSamples() {
    tracker.reset()
    resolutions.removeAll()
    icons.removeAll()
    rows = []
  }

  private func ingest(_ samples: [ProcessNetworkSample]?) {
    guard let samples else {
      clearSamples()
      onStateChange?(.unavailable)
      onUpdate?()
      return
    }
    let hadBaseline = tracker.hasBaseline
    let rates = tracker.ingest(samples, at: ProcessInfo.processInfo.systemUptime)
    guard hadBaseline else { return }
    rows = makeRows(rates)
    onStateChange?(.ready)
    onUpdate?()
  }

  private func makeRows(_ rates: [ProcessNetworkRate]) -> [AppUsageRow] {
    let now = ContinuousClock.now
    let cutoff = now - Self.identityIdleLifetime
    let active = rates.filter { $0.download > 0 || $0.upload > 0 }
    let sampledPIDs = Set(rates.map(\.pid))
    resolutions = resolutions.filter {
      sampledPIDs.contains($0.key) && $0.value.lastActive >= cutoff
    }

    var identities: [Int32: AppNetworkIdentity] = [:]
    var apps: [String: NSRunningApplication] = [:]
    for rate in active {
      let resolution = resolveIdentity(for: rate, now: now)
      resolutions[rate.pid] = resolution
      identities[rate.pid] = resolution.identity
      if apps[resolution.identity.id] == nil { apps[resolution.identity.id] = resolution.app }
    }

    let usages = AppNetworkUsageReducer.top(active, identities: identities)
    let shownIDs = Set(usages.map(\.id))
    icons = icons.filter { shownIDs.contains($0.key) }
    let maxTotal = usages.map(\.total).max() ?? 0
    let overallTotal = active.reduce(0) { $0 + $1.download + $1.upload }
    return usages.map { usage in
      let icon = icons[usage.id] ?? apps[usage.id]?.icon
      if let icon { icons[usage.id] = icon }
      return AppUsageRow(
        name: usage.identity.name,
        icon: icon,
        download: usage.download,
        upload: usage.upload,
        fillFraction: maxTotal > 0 ? CGFloat(usage.total / maxTotal) : 0,
        share: overallTotal > 0 ? usage.total / overallTotal : 0)
    }
  }

  /// Walks the parent chain until a process with a running application is found, so helpers
  /// (Chrome Helper, Codex Service, …) are grouped under their host app.
  private func resolveIdentity(for rate: ProcessNetworkRate, now: ContinuousClock.Instant)
    -> Resolution
  {
    if var cached = resolutions[rate.pid], cached.name == rate.name {
      cached.lastActive = now
      return cached
    }
    var pid = rate.pid
    for _ in 0..<6 {
      if let app = NSRunningApplication(processIdentifier: pid),
        let name = app.localizedName, !name.isEmpty
      {
        return Resolution(
          name: rate.name,
          identity: AppNetworkIdentity(id: app.bundleIdentifier ?? "app-\(pid)", name: name),
          app: app, lastActive: now)
      }
      let parent = ProcessParentResolver.parentPID(of: pid)
      guard parent > 1, parent != pid else { break }
      pid = parent
    }
    return Resolution(
      name: rate.name, identity: AppNetworkIdentity(id: "pid-\(rate.pid)", name: rate.name),
      app: nil, lastActive: now)
  }
}
