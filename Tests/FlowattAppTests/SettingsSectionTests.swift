import Testing

@testable import Flowatt

@Test @MainActor func settingsSectionOrderTitlesAndSymbols() {
  #expect(SettingsSection.allCases == [.settings, .network, .power, .about])
  #expect(
    SettingsSection.allCases.map(\.title) == ["通用", "网络", "功率与风扇", "关于"])
  #expect(
    SettingsSection.allCases.map(\.symbol) == ["gearshape", "network", "bolt", "info.circle"])
  #expect(Set(SettingsSection.allCases.map { $0.id }).count == SettingsSection.allCases.count)
}
