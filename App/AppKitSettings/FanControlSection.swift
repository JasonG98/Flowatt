import AppKit

/// Fan control rows for the settings window. The compact power-panel variant lives in
/// `FanControlCardView`; layout and state branches mirror the previous SwiftUI `FanControlView`.
@MainActor
final class FanControlSection {
  let view = makeVStack(spacing: 8)
  private let model: AppModel
  private let openSetup: () -> Void
  private var isRefreshing = false

  init(model: AppModel, openSetup: @escaping () -> Void) {
    self.model = model
    self.openSetup = openSetup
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
      addFill(SettingsUI.row("风扇控制", control: SettingsUI.caption("此 Mac 无风扇")), to: view)
      return
    }
    if !control.hasCertificate && !control.isOn {
      let controls = makeHStack(spacing: 10)
      addRow(SettingsUI.caption("仅监控"), to: controls)
      addRow(SettingsUI.button("设置…", target: self, action: #selector(openFanSetup)), to: controls)
      addFill(SettingsUI.row("风扇控制", control: controls), to: view)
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
    addFill(toggleRow, to: view)

    let statusRow = makeHStack(spacing: 6)
    statusRow.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 10, right: 0)
    if control.isBusy {
      let spinner = NSProgressIndicator()
      spinner.style = .spinning
      spinner.controlSize = .small
      spinner.startAnimation(nil)
      addRow(spinner, to: statusRow)
    }
    let status = NSTextField(labelWithString: FanControlStatusText.text(for: control))
    status.font = .systemFont(ofSize: 11)
    status.textColor = .secondaryLabelColor
    status.setAccessibilityLabel("风扇状态")
    addRow(status, to: statusRow)
    if control.error != nil || control.status.phase == .failed {
      let info = NSButton(title: "", target: self, action: #selector(showFanError(_:)))
      info.image = NSImage(
        systemSymbolName: "info.circle", accessibilityDescription: "风扇控制错误详情")
      info.bezelStyle = .inline
      info.isBordered = false
      info.toolTip = "查看详情"
      info.setAccessibilityLabel("风扇控制错误详情")
      addRow(info, to: statusRow)
    }
    addRow(makeSpacer(), to: statusRow)
    if control.registrationStatus == .requiresApproval {
      addRow(
        SettingsUI.button("去授权", target: self, action: #selector(openHelperSettings)),
        to: statusRow)
    } else if let seconds = control.status.remainingSeconds {
      let remaining = NSTextField(labelWithString: "\(max(1, (seconds + 59) / 60)) 分钟后恢复")
      remaining.font = .systemFont(ofSize: 11)
      remaining.textColor = .secondaryLabelColor
      addRow(remaining, to: statusRow)
    }
    statusRow.toolTip = control.error ?? control.message
    addFill(statusRow, to: view)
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
