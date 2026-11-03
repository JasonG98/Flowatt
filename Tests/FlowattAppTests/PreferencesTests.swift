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
