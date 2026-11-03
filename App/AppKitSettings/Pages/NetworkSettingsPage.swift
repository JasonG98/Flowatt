import AppKit

/// 网络：刷新间隔、单位与统计网卡。
@MainActor
final class NetworkSettingsPage: SettingsPageController {
  private let intervalPopup = SettingsUI.popup("网速刷新间隔", target: nil, action: nil)
  private let unitPopup = SettingsUI.popup("网速单位", target: nil, action: nil)
  private let interfacePopup = SettingsUI.popup("统计的网卡", target: nil, action: nil)
  private var interfaces: [(name: String, display: String)] = []
  private var isRefreshing = false
  private let intervals: [Double] = [1, 2, 5]

  override func loadView() {
    let scaffold = SettingsPageScaffold(title: "网络")
    intervalPopup.addItems(withTitles: intervals.map { "\(Int($0)) 秒" })
    intervalPopup.widthAnchor.constraint(equalToConstant: 120).isActive = true
    unitPopup.addItems(withTitles: ["字节 / 秒", "比特 / 秒"])
    unitPopup.widthAnchor.constraint(equalToConstant: 120).isActive = true
    interfacePopup.widthAnchor.constraint(equalToConstant: 210).isActive = true
    let rows: [NSView] = [
      SettingsUI.row("刷新间隔", control: intervalPopup),
      SettingsUI.separator(),
      SettingsUI.row("网速单位", control: unitPopup),
      SettingsUI.separator(),
      SettingsUI.row("统计的网卡", control: interfacePopup, help: "自动汇总所有已连接的物理网络接口"),
    ]
    scaffold.addGroup(SettingsUI.group(title: "采样与显示", rows: rows))
    view = scaffold.view

    intervalPopup.target = self
    intervalPopup.action = #selector(intervalChanged)
    unitPopup.target = self
    unitPopup.action = #selector(unitChanged)
    interfacePopup.target = self
    interfacePopup.action = #selector(interfaceChanged)
    refresh()
  }

  override func refresh() {
    guard isViewLoaded else { return }
    isRefreshing = true
    defer { isRefreshing = false }
    if let index = intervals.firstIndex(of: model.preferences.networkInterval) {
      intervalPopup.selectItem(at: index)
    }
    unitPopup.selectItem(at: model.preferences.bits ? 1 : 0)

    let names = model.interfaceNames.keys.sorted().map {
      (name: $0, display: model.interfaceNames[$0] ?? $0)
    }
    let namesKey = names.map { "\($0.name)|\($0.display)" }
    let previousKey = interfaces.map { "\($0.name)|\($0.display)" }
    if namesKey != previousKey {
      interfaces = names
      interfacePopup.removeAllItems()
      interfacePopup.addItem(withTitle: "自动 · 所有物理接口")
      for item in names {
        interfacePopup.addItem(withTitle: "\(item.display) · \(item.name)")
      }
      if !model.preferences.interface.isEmpty,
        !names.contains(where: { $0.name == model.preferences.interface })
      {
        interfacePopup.addItem(withTitle: "\(model.preferences.interface) · 未连接")
      }
    }
    let selected = model.preferences.interface
    if selected.isEmpty {
      interfacePopup.selectItem(at: 0)
    } else if let index = interfaces.firstIndex(where: { $0.name == selected }) {
      interfacePopup.selectItem(at: index + 1)
    } else {
      interfacePopup.selectItem(at: interfacePopup.numberOfItems - 1)
    }
  }

  @objc private func intervalChanged() {
    guard !isRefreshing, intervalPopup.indexOfSelectedItem < intervals.count else { return }
    model.preferences.networkInterval = intervals[intervalPopup.indexOfSelectedItem]
    model.configurationChanged()
  }

  @objc private func unitChanged() {
    guard !isRefreshing else { return }
    model.preferences.bits = unitPopup.indexOfSelectedItem == 1
    model.configurationChanged()
  }

  @objc private func interfaceChanged() {
    guard !isRefreshing else { return }
    let index = interfacePopup.indexOfSelectedItem
    if index == 0 {
      model.preferences.interface = ""
    } else if index >= 1, index <= interfaces.count {
      model.preferences.interface = interfaces[index - 1].name
    } else {
      return
    }
    model.interfaceChanged()
  }
}
