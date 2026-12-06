import Foundation
import Testing

@testable import Flowatt

@Test @MainActor func menuBarContentMigratesLegacySwitchesAndPersists() {
  let name = "FlowattTests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: name)!
  defer { defaults.removePersistentDomain(forName: name) }

  defaults.set(true, forKey: "showNetwork")
  defaults.set(false, forKey: "showPower")
  let preferences = Preferences(defaults: defaults)
  #expect(preferences.menuBarContent == .network)
  #expect(defaults.string(forKey: "menuBarContent") == "network")

  defaults.set("power", forKey: "menuBarContent")
  let reloaded = Preferences(defaults: defaults)
  #expect(reloaded.menuBarContent == .power)
}

@Test @MainActor func menuBarContentKeepsBothOffFallingBackToAll() {
  let name = "FlowattTests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: name)!
  defer { defaults.removePersistentDomain(forName: name) }

  defaults.set(false, forKey: "showNetwork")
  defaults.set(false, forKey: "showPower")
  #expect(Preferences(defaults: defaults).menuBarContent == .all)
}

@Test @MainActor func preferencesOnlyPersistAllowlistedKeysNeverHistoryOrFanState() {
  let name = "FlowattTests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: name)!
  defer { defaults.removePersistentDomain(forName: name) }

  let preferences = Preferences(defaults: defaults)
  preferences.menuBarContent = .power
  preferences.bits = true
  preferences.networkInterval = 2
  preferences.powerInterval = 5
  preferences.interface = "en0"
  preferences.fanDuration = 1800

  let stored = Set(defaults.persistentDomain(forName: name)?.keys ?? [:].keys)
  let allowed: Set<String> = [
    "menuBarContent", "bits", "networkInterval", "powerInterval", "interface", "fanDuration",
  ]
  #expect(stored == allowed)
}

@Test @MainActor func menuBarContentSamplingGatePausesHiddenMetricsUnlessForcedOrPanelOpen() {
  // Panel closed, not forced: hiding a metric pauses its sampling.
  #expect(MenuBarContent.network.effective(forced: false).includesNetwork)
  #expect(!MenuBarContent.network.effective(forced: false).includesPower)
  #expect(!MenuBarContent.power.effective(forced: false).includesNetwork)
  #expect(MenuBarContent.power.effective(forced: false).includesPower)

  // Forced fan cooling overrides network-only so power stays visible and sampled.
  let forced = MenuBarContent.network.effective(forced: true)
  #expect(forced.includesNetwork)
  #expect(forced.includesPower)
}
