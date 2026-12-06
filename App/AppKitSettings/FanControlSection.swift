import AppKit
import FlowattCore
import ServiceManagement

/// Fan control rows for the settings window.
@MainActor
final class FanControlSection {
  struct Controls: Equatable {
    var hasCertificate: Bool
    var isOn: Bool
    var isBusy: Bool
    var waitingForApproval: Bool
    var registrationStatus: SMAppService.Status
    var registrationDescription: String
    var hasError: Bool
    var phase: FanPhase
    var knownFanCount: Int?
  }

  let view = makeVStack(spacing: 8)
  private let model: AppModel
  private let openSetup: () -> Void
  private var lastLayout: (controls: Controls, showsCountdown: Bool)?
  private weak var remainingLabel: NSTextField?
  private weak var statusRow: NSStackView?
  private weak var errorPopover: NSPopover?
  private weak var errorLabel: NSTextField?

  init(model: AppModel, openSetup: @escaping () -> Void) {
    self.model = model
    self.openSetup = openSetup
    refresh()
  }

  func refresh() {
    let control = model.fanControl
    let controls = Controls(
      hasCertificate: control.hasCertificate, isOn: control.isOn, isBusy: control.isBusy,
      waitingForApproval: control.waitingForApproval,
      registrationStatus: control.registrationStatus,
      registrationDescription: control.registrationDescription, hasError: control.error != nil,
      phase: control.status.phase, knownFanCount: model.powerDetails.knownFanCount)
    refresh(
      controls, remainingSeconds: control.status.remainingSeconds,
      message: control.error ?? control.message)
  }

  func refresh(_ controls: Controls, remainingSeconds: Int?, message: String) {
    let layout = (controls, remainingSeconds != nil)
    let remainingText = remainingSeconds.map { "\((max(1, $0) - 1) / 60 + 1) 分钟后恢复" }
    if let lastLayout, lastLayout == layout {
      if let remainingText, remainingLabel?.stringValue != remainingText {
        remainingLabel?.stringValue = remainingText
      }
      if let statusRow, statusRow.toolTip != message {
        statusRow.toolTip = message
        errorLabel?.stringValue = message
      }
      return
    }
    lastLayout = layout
    errorPopover?.close()
    errorLabel = nil
    remainingLabel = nil
    statusRow = nil
    for subview in view.arrangedSubviews {
      view.removeArrangedSubview(subview)
      subview.removeFromSuperview()
    }
    if controls.knownFanCount == 0 && !controls.isOn {
      addFill(SettingsUI.row("风扇控制", control: SettingsUI.caption("此 Mac 无风扇")), to: view)
      return
    }
    if !controls.hasCertificate && !controls.isOn {
      let setupRow = makeHStack(spacing: 10)
      addRow(SettingsUI.caption("仅监控"), to: setupRow)
      addRow(SettingsUI.button("设置…", target: self, action: #selector(openFanSetup)), to: setupRow)
      addFill(SettingsUI.row("风扇控制", control: setupRow), to: view)
      return
    }
    let toggle = SettingsUI.switchControl(
      "最大风扇转速", target: self, action: #selector(fanToggleChanged))
    toggle.state = controls.isOn ? .on : .off
    toggle.isEnabled =
      !controls.isBusy
      && (controls.isOn || (controls.hasCertificate && (controls.knownFanCount ?? 0) > 0))
    let toggleRow = SettingsUI.row(
      "最大风扇转速", control: toggle, help: controls.registrationDescription)
    addFill(toggleRow, to: view)

    let statusRow = makeHStack(spacing: 6)
    self.statusRow = statusRow
    statusRow.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 10, right: 0)
    if controls.isBusy {
      let spinner = NSProgressIndicator()
      spinner.style = .spinning
      spinner.controlSize = .small
      spinner.startAnimation(nil)
      addRow(spinner, to: statusRow)
    }
    let status = NSTextField(
      labelWithString: FanControlStatusText.text(
        waitingForApproval: controls.waitingForApproval, phase: controls.phase,
        hasError: controls.hasError, registrationStatus: controls.registrationStatus))
    status.font = .systemFont(ofSize: 11)
    status.textColor = .secondaryLabelColor
    status.setAccessibilityLabel("风扇状态")
    addRow(status, to: statusRow)
    if controls.hasError || controls.phase == .failed {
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
    if controls.registrationStatus == .requiresApproval {
      addRow(
        SettingsUI.button("去授权", target: self, action: #selector(openHelperSettings)),
        to: statusRow)
    } else if let remainingText {
      let remaining = NSTextField(labelWithString: remainingText)
      remainingLabel = remaining
      remaining.font = .systemFont(ofSize: 11)
      remaining.textColor = .secondaryLabelColor
      addRow(remaining, to: statusRow)
    }
    statusRow.toolTip = message
    addFill(statusRow, to: view)
  }

  @objc private func fanToggleChanged(_ sender: NSSwitch) {
    model.fanControl.setEnabled(sender.state == .on, duration: model.preferences.fanDuration)
    refresh()
  }

  @objc private func openFanSetup() { openSetup() }

  @objc private func openHelperSettings() { model.fanControl.openSettings() }

  @objc private func showFanError(_ sender: NSButton) {
    if let errorPopover, errorPopover.isShown {
      errorPopover.close()
      return
    }
    guard let message = statusRow?.toolTip else { return }
    let label = NSTextField(wrappingLabelWithString: message)
    errorLabel = label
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
    errorPopover = popover
  }
}
