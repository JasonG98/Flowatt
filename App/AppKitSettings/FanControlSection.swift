import AppKit

/// Reusable fan control rows for the settings window (and later the power panel in Phase B2).
/// Layout and state branches mirror the previous SwiftUI `FanControlView`.
@MainActor
final class FanControlSection {
  let view = NSStackView()
  private let model: AppModel
  private let openSetup: () -> Void
  private var isRefreshing = false

  init(model: AppModel, openSetup: @escaping () -> Void) {
    self.model = model
    self.openSetup = openSetup
    view.orientation = .vertical
    view.alignment = .leading
    view.spacing = 8
    refresh()
  }

  func refresh() {
    isRefreshing = true
    defer { isRefreshing = false }
    for subview in view.arrangedSubviews {
      view.removeArrangedSubview(subview)
      subview.removeFromSuperview()
    }
    let control = model.fanControl
    if model.powerDetails.knownFanCount == 0 && !control.isOn {
      addRow(SettingsUI.caption("此 Mac 无风扇"))
      return
    }
    if !control.hasCertificate && !control.isOn {
      let row = NSStackView(views: [
        SettingsUI.rowLabel("风扇控制"), NSView(), SettingsUI.caption("仅监控"),
        SettingsUI.button("设置…", target: self, action: #selector(openFanSetup)),
      ])
      row.orientation = .horizontal
      row.alignment = .centerY
      row.spacing = 10
      addRow(row)
      return
    }
    let toggle = SettingsUI.switchControl(
      "最大风扇转速", target: self, action: #selector(fanToggleChanged))
    toggle.state = control.isOn ? .on : .off
    toggle.toolTip = control.registrationDescription
    toggle.setAccessibilityHelp(control.registrationDescription)
    toggle.isEnabled =
      !(control.isBusy
      || (!control.isOn && (!control.hasCertificate || model.powerDetails.knownFanCount == 0)))
    let toggleRow = SettingsUI.row(
      "最大风扇转速", control: toggle, help: control.registrationDescription)
    addRow(toggleRow)

    var statusViews: [NSView] = []
    if control.isBusy {
      let spinner = NSProgressIndicator()
      spinner.style = .spinning
      spinner.controlSize = .small
      spinner.startAnimation(nil)
      statusViews.append(spinner)
    }
    let status = NSTextField(labelWithString: FanControlStatusText.text(for: control))
    status.font = .systemFont(ofSize: 11)
    status.textColor = .secondaryLabelColor
    status.setAccessibilityLabel("风扇状态")
    statusViews.append(status)
    if control.error != nil || control.status.phase == .failed {
      let info = NSButton(title: "", target: self, action: #selector(showFanError(_:)))
      info.image = NSImage(
        systemSymbolName: "info.circle", accessibilityDescription: "风扇控制错误详情")
      info.bezelStyle = .inline
      info.isBordered = false
      info.toolTip = "查看详情"
      info.setAccessibilityLabel("风扇控制错误详情")
      statusViews.append(info)
    }
    statusViews.append(NSView())
    if control.registrationStatus == .requiresApproval {
      statusViews.append(
        SettingsUI.button("去授权", target: self, action: #selector(openHelperSettings)))
    } else if let seconds = control.status.remainingSeconds {
      let remaining = NSTextField(labelWithString: "\(max(1, (seconds + 59) / 60)) 分钟后恢复")
      remaining.font = .systemFont(ofSize: 11)
      remaining.textColor = .secondaryLabelColor
      statusViews.append(remaining)
    }
    let statusRow = NSStackView(views: statusViews)
    statusRow.orientation = .horizontal
    statusRow.alignment = .centerY
    statusRow.spacing = 6
    statusRow.toolTip = control.error ?? control.message
    addRow(statusRow)
  }

  private func addRow(_ row: NSView) {
    view.addArrangedSubview(row)
    row.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
  }

  @objc private func fanToggleChanged(_ sender: NSSwitch) {
    guard !isRefreshing else { return }
    model.fanControl.setEnabled(sender.state == .on, duration: model.preferences.fanDuration)
    refresh()
  }

  @objc private func openFanSetup() { openSetup() }

  @objc private func openHelperSettings() { model.fanControl.openSettings() }

  @objc private func showFanError(_ sender: NSButton) {
    let control = model.fanControl
    let label = NSTextField(wrappingLabelWithString: control.error ?? control.message)
    label.font = .systemFont(ofSize: 12)
    label.isSelectable = true
    label.preferredMaxLayoutWidth = 280
    let controller = NSViewController()
    let container = NSView()
    label.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
      label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
      label.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
      label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14),
      container.widthAnchor.constraint(equalToConstant: 280),
    ])
    controller.view = container
    let popover = NSPopover()
    popover.contentViewController = controller
    popover.behavior = .transient
    popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
  }
}
