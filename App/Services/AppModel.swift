import AppKit
import FlowattCore
import FlowattPlatform
import Foundation
import Observation

nonisolated protocol AppSampling: Actor {
  func reset()
  func interfaceNames() -> [String: String]
  func networkSample(interface: String) async throws -> NetworkSample
  func powerSample(details: Bool) async -> PowerSample
}

extension SamplingService: AppSampling {}

@Observable final class AppModel {
  let preferences: Preferences
  let fanControl: FanControlModel
  let loginItem: LoginItemController
  var network = NetworkSample()
  var power = PowerSample()
  let powerDetails: PowerDetailStore
  var networkError: String?
  var interfaceNames: [String: String] = [:]
  var isPanelOpen = false
  var networkHistory = RingBuffer<HistoryPoint>(capacity: 61)
  var powerHistory = RingBuffer<HistoryPoint>(capacity: 301)
  @ObservationIgnored private let sampler: any AppSampling
  @ObservationIgnored private var samplingTask: Task<Void, Never>?
  @ObservationIgnored private var serviceRefreshTask: Task<Void, Never>?
  @ObservationIgnored private var lastServiceCheck = -Double.infinity
  @ObservationIgnored private var lastPower = -Double.infinity
  @ObservationIgnored private var lastNetwork = -Double.infinity
  @ObservationIgnored private var samplingGeneration = 0
  @ObservationIgnored private var samplingContent = MenuBarContent.all
  @ObservationIgnored private var needsNetworkReset = true
  @ObservationIgnored private var lastStatusUpdate = -Double.infinity
  @ObservationIgnored private var statusBarWasActive = false
  @ObservationIgnored var onStatusChange: (() -> Void)?
  @ObservationIgnored var onOpenFanSetup: (() -> Void)?

  init(
    sampler: any AppSampling = SamplingService(), preferences: Preferences = Preferences(),
    fanControl: FanControlModel = FanControlModel(),
    loginItem: LoginItemController = LoginItemController()
  ) {
    self.sampler = sampler
    self.preferences = preferences
    self.fanControl = fanControl
    self.loginItem = loginItem
    powerDetails = PowerDetailStore { await sampler.powerSample(details: true) }
  }

  func start() {
    guard samplingTask == nil else { return }
    samplingGeneration += 1
    needsNetworkReset = true
    refreshServices()
    // The event-driven refresh above covers launch/wake; do not query again on the first tick.
    lastServiceCheck = ProcessInfo.processInfo.systemUptime
    fanControl.onChange = { [weak self] in
      self?.updateSamplingConfiguration()
      self?.refreshStatusBarImmediately()
    }
    fanControl.stop()
    samplingTask = Task { [weak self] in
      guard let self else { return }
      let names = await sampler.interfaceNames()
      guard !Task.isCancelled else { return }
      interfaceNames = names
      while !Task.isCancelled {
        await sample()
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
    network = NetworkSample()
    networkError = nil
    power = PowerSample()
    lastPower = -.infinity
    lastNetwork = -.infinity
    start()
  }
  func configurationChanged() {
    updateSamplingConfiguration(reschedule: true)
    refreshStatusBarImmediately()
  }
  func interfaceChanged() {
    networkHistory.removeAll()
    network = NetworkSample()
    networkError = nil
    needsNetworkReset = true
    configurationChanged()
  }
  func openPanel() {
    guard !isPanelOpen else { return }
    isPanelOpen = true
    // Settings may have read fan details long before this panel opened.
    if powerDetails.sample.detailsLoaded { powerDetails.invalidate() }
    updateSamplingConfiguration(reschedule: true)
    refreshServices()
    // Show the panel immediately; power details fill in as soon as the detailed read lands.
    Task { [weak self] in
      guard let self, isPanelOpen else { return }
      await preparePowerPanel()
    }
  }

  func closePanel() {
    guard isPanelOpen else { return }
    isPanelOpen = false
    powerDetails.invalidate()
    updateSamplingConfiguration(reschedule: true)
  }
  /// Event-driven refresh of the SMAppService registration state. Both synchronous status
  /// reads run off the main thread; only Sendable `Int` raw values cross back to MainActor.
  func refreshServices() {
    serviceRefreshTask?.cancel()
    serviceRefreshTask = Task { [weak self] in
      let loginRaw = await ServiceStatusProbe.loginItemRawStatus()
      guard !Task.isCancelled else { return }
      let helperRaw = await ServiceStatusProbe.helperRawStatus()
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
  private var statusBarIsActive: Bool { isPanelOpen || NSApplication.shared.isActive }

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
        lastUpdate: lastStatusUpdate, now: now, isActive: NSApplication.shared.isActive,
        panelOpen: isPanelOpen)
    else { return }
    refreshStatusBarImmediately(now: now)
  }

  func preparePowerPanel() async {
    updateSamplingConfiguration()
    let generation = samplingGeneration
    await powerDetails.refresh()
    guard generation == samplingGeneration, !Task.isCancelled, samplingContent.includesPower else {
      return
    }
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
  private func updateSamplingConfiguration(reschedule: Bool = false) {
    let content =
      isPanelOpen ? .all : preferences.menuBarContent.effective(forced: fanControl.status.isForced)
    guard reschedule || content != samplingContent else { return }
    if samplingContent.includesNetwork && !content.includesNetwork {
      network = NetworkSample()
      networkError = nil
      needsNetworkReset = true
    }
    if samplingContent.includesPower && !content.includesPower { power = PowerSample() }
    samplingContent = content
    samplingGeneration += 1
    lastNetwork = -.infinity
    lastPower = -.infinity
  }

  func sample() async {
    updateSamplingConfiguration()
    let generation = samplingGeneration
    let now = ProcessInfo.processInfo.systemUptime
    if needsNetworkReset {
      needsNetworkReset = false
      await sampler.reset()
      guard generation == samplingGeneration, !Task.isCancelled else { return }
    }
    if samplingContent.includesNetwork, now - lastNetwork >= preferences.networkInterval {
      lastNetwork = now
      do {
        let sampled = try await sampler.networkSample(interface: preferences.interface)
        guard generation == samplingGeneration && !Task.isCancelled else { return }
        network = sampled
        networkError = nil
        if !sampled.interfaces.isEmpty {
          networkHistory.append(HistoryPoint(first: network.download, second: network.upload))
        }
      } catch {
        guard generation == samplingGeneration && !Task.isCancelled else { return }
        networkError = error.localizedDescription
        network = NetworkSample()
        needsNetworkReset = true
      }
    }
    if samplingContent.includesPower, now - lastPower >= preferences.powerInterval {
      lastPower = now
      if isPanelOpen {
        await preparePowerPanel()
      } else {
        let sampled = await sampler.powerSample(details: false)
        guard generation == samplingGeneration && !Task.isCancelled else { return }
        power = sampled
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
