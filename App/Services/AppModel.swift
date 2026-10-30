import AppKit
import FlowattCore
import FlowattPlatform
import Foundation
import Observation

@Observable final class AppModel {
  let preferences = Preferences()
  let fanControl = FanControlModel()
  let loginItem = LoginItemController()
  var network = NetworkSample()
  var power = PowerSample()
  let powerDetails: PowerDetailStore
  var networkError: String?
  var interfaceNames: [String: String] = [:]
  var visiblePanel: PanelKind?
  var networkHistory = RingBuffer<HistoryPoint>(capacity: 61)
  var powerHistory = RingBuffer<HistoryPoint>(capacity: 301)
  @ObservationIgnored private let sampler: SamplingService
  @ObservationIgnored private var samplingTask: Task<Void, Never>?
  @ObservationIgnored private var serviceRefreshTask: Task<Void, Never>?
  @ObservationIgnored private var lastServiceCheck = -Double.infinity
  @ObservationIgnored private var lastPower = -Double.infinity
  @ObservationIgnored private var lastNetwork = -Double.infinity
  @ObservationIgnored private var samplingGeneration = 0
  @ObservationIgnored private var lastStatusUpdate = -Double.infinity
  @ObservationIgnored private var statusBarWasActive = false
  @ObservationIgnored var onStatusChange: (() -> Void)?
  @ObservationIgnored var onOpenFanSetup: (() -> Void)?

  init(sampler: SamplingService = SamplingService()) {
    self.sampler = sampler
    powerDetails = PowerDetailStore { await sampler.powerSample(details: true) }
  }

  func start() {
    guard samplingTask == nil else { return }
    samplingGeneration += 1
    let generation = samplingGeneration
    refreshServices()
    // The event-driven refresh above covers launch/wake; do not query again on the first tick.
    lastServiceCheck = ProcessInfo.processInfo.systemUptime
    fanControl.onChange = { [weak self] in self?.refreshStatusBarImmediately() }
    fanControl.stop()
    samplingTask = Task { [weak self] in
      guard let self else { return }
      await sampler.reset()
      interfaceNames = await sampler.interfaceNames()
      while !Task.isCancelled && generation == samplingGeneration {
        await sample(generation: generation)
        try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(100))
      }
    }
  }
  func pause() {
    samplingGeneration += 1
    samplingTask?.cancel()
    samplingTask = nil
    powerDetails.invalidate()
    fanControl.stop()
  }
  func wake() {
    networkHistory.removeAll()
    powerHistory.removeAll()
    lastPower = -.infinity
    lastNetwork = -.infinity
    start()
  }
  func configurationChanged() {
    lastPower = -.infinity
    lastNetwork = -.infinity
    refreshStatusBarImmediately()
  }
  func interfaceChanged() {
    networkHistory.removeAll()
    network = NetworkSample()
    configurationChanged()
  }
  func openPanel(_ kind: PanelKind) {
    visiblePanel = kind
    refreshServices()
    lastPower = -.infinity
  }
  /// Event-driven refresh of the SMAppService registration state. Both synchronous status
  /// reads run off the main thread; only Sendable `Int` raw values cross back to MainActor.
  func refreshServices() {
    serviceRefreshTask?.cancel()
    serviceRefreshTask = Task { [weak self] in
      let loginRaw = await LoginItemStatusProbe.readRawStatus()
      guard !Task.isCancelled else { return }
      let helperRaw = await HelperRegistrationProbe.readRawStatus()
      guard let self, !Task.isCancelled else { return }
      loginItem.apply(loginRaw)
      fanControl.applyRegistrationRawValue(helperRaw)
    }
    // App activation, panel open and settings window create all funnel through this event:
    // refresh the menu bar now instead of waiting for the next sampling tick. Idle background
    // ticks (periodic service refresh) must not bypass the 2 s throttle.
    if statusBarIsActive { refreshStatusBarImmediately() }
  }

  /// True while the menu bar should use the 1 s cadence.
  private var statusBarIsActive: Bool { visiblePanel != nil || NSApp.isActive }

  /// Event-driven menu-bar update (activation, panel, settings, configuration, fan state).
  /// Bypasses the adaptive throttle and restarts the interval bookkeeping.
  private func refreshStatusBarImmediately(
    now: TimeInterval = ProcessInfo.processInfo.systemUptime
  ) {
    lastStatusUpdate = now
    statusBarWasActive = statusBarIsActive
    onStatusChange?()
  }

  /// Sampling-loop menu-bar update: writes AppKit status content only when the adaptive
  /// interval has elapsed (1 s active / 2 s idle). Sampling and data updates keep their cadence.
  private func refreshStatusBarIfDue(now: TimeInterval) {
    let active = statusBarIsActive
    if StatusBarRefreshPolicy.becameActive(from: statusBarWasActive, to: active) {
      refreshStatusBarImmediately(now: now)
      return
    }
    statusBarWasActive = active
    guard
      StatusBarRefreshPolicy.shouldRefresh(
        lastUpdate: lastStatusUpdate, now: now, isActive: NSApp.isActive,
        panelOpen: visiblePanel != nil)
    else { return }
    refreshStatusBarImmediately(now: now)
  }

  func preparePowerPanel() async {
    let generation = samplingGeneration
    await powerDetails.refresh()
    guard generation == samplingGeneration, !Task.isCancelled else { return }
    power = powerDetails.sample
    lastPower = ProcessInfo.processInfo.systemUptime
    refreshStatusBarImmediately()
  }
  func refreshInterfaces() {
    Task { interfaceNames = await sampler.interfaceNames() }
  }
  func terminate() async {
    samplingTask?.cancel()
    serviceRefreshTask?.cancel()
    samplingGeneration += 1
    powerDetails.invalidate()
    await fanControl.terminate()
  }
  private func sample(generation: Int) async {
    let now = ProcessInfo.processInfo.systemUptime
    if preferences.showNetwork, now - lastNetwork >= preferences.networkInterval {
      lastNetwork = now
      do {
        let sampled = try await sampler.networkSample(interface: preferences.interface)
        guard generation == samplingGeneration && !Task.isCancelled else { return }
        network = sampled
        networkError = nil
        networkHistory.append(HistoryPoint(first: network.download, second: network.upload))
      } catch {
        guard generation == samplingGeneration && !Task.isCancelled else { return }
        networkError = error.localizedDescription
        network = NetworkSample()
        await sampler.reset()
      }
    }
    if preferences.showPower || fanControl.status.isForced,
      now - lastPower >= preferences.powerInterval
    {
      lastPower = now
      if visiblePanel == .power {
        await preparePowerPanel()
      } else {
        let sampled = await sampler.powerSample(details: false)
        guard generation == samplingGeneration && !Task.isCancelled else { return }
        // A compact read started before a click must not erase the new detail snapshot.
        if visiblePanel != .power { power = sampled }
      }
      guard generation == samplingGeneration && !Task.isCancelled else { return }
      if let watts = power.systemWatts { powerHistory.append(HistoryPoint(first: watts)) }
    }
    let serviceCadence = ServiceRefreshCadence.interval(
      waitingForApproval: fanControl.waitingForApproval,
      requiresApproval: fanControl.registrationStatus == .requiresApproval
        || loginItem.status == .requiresApproval,
      restoring: fanControl.status.phase == .restoring,
      fanForced: fanControl.status.isForced)
    if now - lastServiceCheck >= serviceCadence {
      lastServiceCheck = now
      refreshServices()
      await fanControl.checkRecovery()
    }
    refreshStatusBarIfDue(now: now)
  }
}

enum PanelKind { case network, power }

/// How often the app re-reads SMAppService registration status when no event triggers it.
/// Idle monitoring stays at 60 s; authorization, recovery and forced-fan states need 5 s.
enum ServiceRefreshCadence {
  static let idleInterval: TimeInterval = 60
  static let activeInterval: TimeInterval = 5

  static func interval(
    waitingForApproval: Bool, requiresApproval: Bool, restoring: Bool, fanForced: Bool
  ) -> TimeInterval {
    if waitingForApproval || requiresApproval || restoring || fanForced {
      return activeInterval
    }
    return idleInterval
  }
}
