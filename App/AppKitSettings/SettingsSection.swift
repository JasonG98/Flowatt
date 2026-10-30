import AppKit

/// The four AppKit settings pages. Order is part of the sidebar contract and is tested.
enum SettingsSection: CaseIterable, Identifiable {
  case settings, network, power, about

  var id: Self { self }

  var title: String {
    switch self {
    case .settings: "通用"
    case .network: "网络"
    case .power: "功率与风扇"
    case .about: "关于"
    }
  }

  var symbol: String {
    switch self {
    case .settings: "gearshape"
    case .network: "network"
    case .power: "bolt"
    case .about: "info.circle"
    }
  }
}
