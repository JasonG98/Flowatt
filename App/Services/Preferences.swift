import Foundation
import Observation

/// What the single Flowatt menu-bar item shows. `all` is the merged two-row network + power item.
enum MenuBarContent: String, CaseIterable, Sendable {
  case all
  case network
  case power

  var title: String {
    switch self {
    case .all: "网速 + 功率"
    case .network: "仅网速"
    case .power: "仅功率"
    }
  }

  var includesNetwork: Bool { self != .power }
  var includesPower: Bool { self != .network }

  /// Forced cooling is a safety-relevant state; never hide the power segment for it.
  /// Both the renderer and the sampling gate derive what to show from this one rule.
  func effective(forced: Bool) -> MenuBarContent {
    forced && self == .network ? .all : self
  }

  /// Old builds stored two independent switches; both-off was impossible then and maps to `all`.
  static func migrated(network: Bool, power: Bool) -> MenuBarContent {
    if network && power { return .all }
    if network { return .network }
    if power { return .power }
    return .all
  }
}

@Observable final class Preferences {
  private let defaults: UserDefaults
  var menuBarContent: MenuBarContent {
    didSet { defaults.set(menuBarContent.rawValue, forKey: Key.menuBarContent) }
  }
  var bits: Bool { didSet { defaults.set(bits, forKey: Key.bits) } }
  var networkInterval: Double {
    didSet { defaults.set(networkInterval, forKey: Key.networkInterval) }
  }
  var powerInterval: Double {
    didSet { defaults.set(powerInterval, forKey: Key.powerInterval) }
  }
  var interface: String { didSet { defaults.set(interface, forKey: Key.interface) } }
  var fanDuration: Double { didSet { defaults.set(fanDuration, forKey: Key.fanDuration) } }

  private enum Key {
    static let menuBarContent = "menuBarContent"
    static let bits = "bits"
    static let networkInterval = "networkInterval"
    static let powerInterval = "powerInterval"
    static let interface = "interface"
    static let fanDuration = "fanDuration"
    static let legacyShowNetwork = "showNetwork"
    static let legacyShowPower = "showPower"
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    if let raw = defaults.string(forKey: Key.menuBarContent),
      let saved = MenuBarContent(rawValue: raw)
    {
      menuBarContent = saved
    } else {
      let network = defaults.object(forKey: Key.legacyShowNetwork) as? Bool ?? true
      let power = defaults.object(forKey: Key.legacyShowPower) as? Bool ?? true
      let migrated = MenuBarContent.migrated(network: network, power: power)
      menuBarContent = migrated
      // Persist the migration once so later launches never re-read the legacy switches.
      defaults.set(migrated.rawValue, forKey: Key.menuBarContent)
    }
    bits = defaults.bool(forKey: Key.bits)
    let network = defaults.double(forKey: Key.networkInterval)
    networkInterval = [1.0, 2, 5].contains(network) ? network : 1
    let power = defaults.double(forKey: Key.powerInterval)
    powerInterval = [1.0, 2, 5, 10].contains(power) ? power : 2
    interface = defaults.string(forKey: Key.interface) ?? ""
    let duration = defaults.object(forKey: Key.fanDuration) as? Double ?? 900
    fanDuration = [0.0, 900, 1800, 3600].contains(duration) ? duration : 900
  }
}
