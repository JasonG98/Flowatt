import AppKit

/// 功率与风扇：功率刷新间隔、风扇控制与恢复时长、移除后台助手。
@MainActor
final class PowerSettingsPage: SettingsPageController {
  private lazy var scaffold = SettingsPageScaffold(title: "功率与风扇")
  private lazy var fanSection = FanControlSection(model: model) { [weak self] in
    self?.model.onOpenFanSetup?()
  }
  private let intervalPopup = SettingsUI.popup("功率刷新间隔", target: nil, action: nil)
  private let durationPopup = SettingsUI.popup("全速后恢复自动", target: nil, action: nil)
  private let removeButton = SettingsUI.button(
    "移除风扇控制助手", target: nil, action: nil)
  private var removeGroup: NSView?
  private let intervals: [Double] = [1, 2, 5, 10]
  private let durations: [Double] = [900, 1800, 3600, 0]
  private var isRefreshing = false

  override func loadView() {
    intervalPopup.addItems(withTitles: intervals.map { "\(Int($0)) 秒" })
    intervalPopup.widthAnchor.constraint(equalToConstant: 120).isActive = true
    durationPopup.addItems(withTitles: ["15 分钟", "30 分钟", "60 分钟", "不限"])
    durationPopup.widthAnchor.constraint(equalToConstant: 120).isActive = true
    scaffold.addGroup(
      SettingsUI.group(
        title: "功率",
        rows: [
          SettingsUI.row("刷新间隔", control: intervalPopup)
        ]))
    scaffold.addGroup(
      SettingsUI.group(
        title: "风扇",
        rows: [
          fanSection.view,
          SettingsUI.separator(),
          SettingsUI.row("全速后恢复自动", control: durationPopup, help: "用于下一次全速运行"),
        ]))
    removeButton.target = self
    removeButton.action = #selector(removeHelper)
    let removeRow = SettingsUI.row("后台风扇助手", control: removeButton)
    removeGroup = SettingsUI.group(title: nil, rows: [removeRow])
    view = scaffold.view
    intervalPopup.target = self
    intervalPopup.action = #selector(intervalChanged)
    durationPopup.target = self
    durationPopup.action = #selector(durationChanged)
    refresh()
  }

  override func refresh() {
    guard isViewLoaded else { return }
    isRefreshing = true
    defer { isRefreshing = false }
    if let index = intervals.firstIndex(of: model.preferences.powerInterval) {
      intervalPopup.selectItem(at: index)
    }
    if let index = durations.firstIndex(of: model.preferences.fanDuration) {
      durationPopup.selectItem(at: index)
    }
    fanSection.refresh()
    removeButton.isEnabled = !model.fanControl.isBusy
    updateRemoveGroup()
  }

  private func updateRemoveGroup() {
    guard let removeGroup else { return }
    let shouldShow = model.fanControl.canRemoveHelper
    let isVisible = removeGroup.superview != nil
    if shouldShow && !isVisible {
      scaffold.addGroup(removeGroup)
    } else if !shouldShow && isVisible {
      scaffold.column.removeArrangedSubview(removeGroup)
      removeGroup.removeFromSuperview()
    }
  }

  @objc private func intervalChanged() {
    let index = intervalPopup.indexOfSelectedItem
    guard !isRefreshing, intervals.indices.contains(index) else { return }
    model.preferences.powerInterval = intervals[index]
    model.configurationChanged()
  }

  @objc private func durationChanged() {
    let index = durationPopup.indexOfSelectedItem
    guard !isRefreshing, durations.indices.contains(index) else { return }
    model.preferences.fanDuration = durations[index]
  }

  @objc private func removeHelper() { model.fanControl.removeHelper() }
}
