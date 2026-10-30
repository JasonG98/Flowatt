import Foundation
import Observation

@Observable final class Preferences {
  private let defaults: UserDefaults
  var showNetwork: Bool { didSet { defaults.set(showNetwork, forKey: "showNetwork") } }
  var showPower: Bool { didSet { defaults.set(showPower, forKey: "showPower") } }
  var bits: Bool { didSet { defaults.set(bits, forKey: "bits") } }
  var networkInterval: Double {
    didSet { defaults.set(networkInterval, forKey: "networkInterval") }
  }
  var powerInterval: Double { didSet { defaults.set(powerInterval, forKey: "powerInterval") } }
  var interface: String { didSet { defaults.set(interface, forKey: "interface") } }
  var fanDuration: Double { didSet { defaults.set(fanDuration, forKey: "fanDuration") } }
  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let networkEnabled = defaults.object(forKey: "showNetwork") as? Bool ?? true
    let powerEnabled = defaults.object(forKey: "showPower") as? Bool ?? true
    showNetwork = networkEnabled || !powerEnabled
    showPower = powerEnabled
    bits = defaults.bool(forKey: "bits")
    let network = defaults.double(forKey: "networkInterval")
    networkInterval = [1.0, 2, 5].contains(network) ? network : 1
    let power = defaults.double(forKey: "powerInterval")
    powerInterval = [1.0, 2, 5, 10].contains(power) ? power : 2
    interface = defaults.string(forKey: "interface") ?? ""
    let duration = defaults.object(forKey: "fanDuration") as? Double ?? 900
    fanDuration = [0.0, 900, 1800, 3600].contains(duration) ? duration : 900
  }
}
