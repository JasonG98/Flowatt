import AppKit
import FlowattCore
import ServiceManagement

// MARK: - Fan readout

enum FanGauge {
  /// Fraction of the SMC maximum used by the tick-bar readout.
  static func fraction(current: Double, maximum: Double) -> Double {
    guard maximum > 0, current.isFinite, maximum.isFinite else { return 0 }
    return min(1, max(0, current / maximum))
  }
}

final class FanTickBarView: NSView {
  private var fraction: CGFloat = 0
  private let count = 24

  init() {
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    heightAnchor.constraint(equalToConstant: 7).isActive = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(fraction: CGFloat) {
    self.fraction = min(1, max(0, fraction))
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let gap: CGFloat = 2
    let width = (bounds.width - CGFloat(count - 1) * gap) / CGFloat(count)
    let activeColor = PanelPalette.energy.withAlphaComponent(0.7)
    for index in 0..<count {
      let rect = NSRect(
        x: CGFloat(index) * (width + gap), y: 0, width: max(0, width), height: bounds.height)
      let active = Double(index) / Double(count) < Double(fraction)
      (active ? activeColor : NSColor.labelColor.withAlphaComponent(0.08)).setFill()
      NSBezierPath(roundedRect: rect, xRadius: 1, yRadius: 1).fill()
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
}

final class FanReadoutView: NSView {
  private let id: Int
  private let titleLabel: NSTextField
  private let stoppedLabel = makeLabel(
    "已停转", font: PanelPalette.text(9), color: .secondaryLabelColor)
  private let valueView = BigInstrumentValueView(size: 28)
  private let tickBar = FanTickBarView()
  private let minimumLabel = makeLabel("", font: PanelPalette.text(9), color: .secondaryLabelColor)
  private let maximumLabel = makeLabel("", font: PanelPalette.text(9), color: .secondaryLabelColor)
  private var fan: FanSample?

  init(id: Int) {
    self.id = id
    titleLabel = makeLabel("风扇 \(id + 1)", font: PanelPalette.text(10), color: .secondaryLabelColor)
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    let header = makeHStack(spacing: 4)
    addRow(titleLabel, to: header)
    addRow(makeSpacer(), to: header)
    addRow(stoppedLabel, to: header)
    let footer = makeHStack(spacing: 2)
    addRow(minimumLabel, to: footer)
    addRow(makeSpacer(), to: footer)
    addRow(maximumLabel, to: footer)
    let stack = makeVStack(spacing: 5)
    addFill(header, to: stack)
    addRow(valueView, to: stack)
    addFill(tickBar, to: stack)
    addFill(footer, to: stack)
    addSubview(stack)
    pinEdges(stack, to: self)
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    update(fan: nil)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(fan: FanSample?) {
    self.fan = fan
    let current = fan.map { String(Int($0.current)) } ?? "—"
    let minimum = fan.map { String(Int($0.minimum)) } ?? "—"
    let maximum = fan.map { String(Int($0.maximum)) } ?? "—"
    valueView.update(value: current, unit: "RPM")
    stoppedLabel.isHidden = !(fan?.current == 0)
    tickBar.update(
      fraction: CGFloat(
        FanGauge.fraction(current: fan?.current ?? 0, maximum: fan?.maximum ?? 0)))
    minimumLabel.stringValue = "标称最低 \(minimum)"
    maximumLabel.stringValue = "最高 \(maximum)"
    toolTip =
      "当前 \(current) RPM；标称最低 \(minimum) RPM；最高 \(maximum) RPM。系统自动模式可低于标称最低值或停转。"
    setAccessibilityLabel("风扇 \(id + 1)")
    setAccessibilityValue("当前 \(current) RPM，标称最低 \(minimum)，最高 \(maximum) RPM")
  }
}

// MARK: - Fan control

final class FanControlCardView: NSView {
  private let model: AppModel
  private let contentHost = NSView()
  private var errorPopover: NSPopover?
  private var lastStructureSignature: String?
  private weak var remainingLabel: NSTextField?

  init(model: AppModel) {
    self.model = model
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    wantsLayer = true
    layer?.cornerRadius = 14
    layer?.cornerCurve = .continuous
    layer?.borderWidth = 0.5
    contentHost.translatesAutoresizingMaskIntoConstraints = false
    addSubview(contentHost)
    pinEdges(
      contentHost, to: self, insets: NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10))
    refresh()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func refresh() {
    performWithResolvedColors {
      layer?.backgroundColor = PanelPalette.cardBackground.cgColor
      layer?.borderColor = PanelPalette.cardBorder.cgColor
    }
    let control = model.fanControl
    let signature = [
      String(control.hasCertificate), String(control.isOn), String(control.isBusy),
      String(control.waitingForApproval), String(describing: control.registrationStatus),
      control.error ?? "-", String(describing: control.status.phase),
      String(control.status.remainingSeconds != nil),
      String(model.powerDetails.knownFanCount ?? -1),
    ].joined(separator: "|")
    if signature == lastStructureSignature {
      updateRemainingText(control)
      return
    }
    lastStructureSignature = signature
    remainingLabel = nil
    for subview in contentHost.subviews {
      subview.removeFromSuperview()
    }
    if model.powerDetails.knownFanCount == 0 && !control.isOn {
      let label = makeLabel("此 Mac 无风扇", font: PanelPalette.text(11), color: .secondaryLabelColor)
      contentHost.addSubview(label)
      pinEdges(label, to: contentHost)
      return
    }
    if !control.hasCertificate && !control.isOn {
      let title = makeLabel("风扇控制", font: PanelPalette.text(13))
      let onlyMonitor = makeLabel(
        "仅监控", font: PanelPalette.text(11), color: .secondaryLabelColor)
      let settingsButton = NSButton(
        title: "设置…", target: self, action: #selector(openFanSetup))
      settingsButton.controlSize = .small
      settingsButton.bezelStyle = .rounded
      let row = makeHStack(spacing: 8)
      addRow(title, to: row)
      addRow(makeSpacer(), to: row)
      addRow(onlyMonitor, to: row)
      addRow(settingsButton, to: row)
      contentHost.addSubview(row)
      pinEdges(row, to: contentHost)
      return
    }
    buildControlContent(control: control)
  }

  private func buildControlContent(control: FanControlModel) {
    let toggle = NSSwitch()
    toggle.controlSize = .small
    toggle.state = control.isOn ? .on : .off
    toggle.target = self
    toggle.action = #selector(toggleChanged)
    toggle.isEnabled =
      !control.isBusy && (control.isOn || (control.hasCertificate && fanCount != 0))
    toggle.toolTip = control.registrationDescription
    toggle.setAccessibilityLabel("最大风扇转速")
    let toggleTitle = makeLabel("最大风扇转速", font: PanelPalette.text(13))
    let toggleRow = makeHStack(spacing: 8)
    addRow(toggleTitle, to: toggleRow)
    addRow(makeSpacer(), to: toggleRow)
    addRow(toggle, to: toggleRow)

    let statusRow = makeHStack(spacing: 6)
    if control.isBusy {
      let spinner = NSProgressIndicator()
      spinner.style = .spinning
      spinner.controlSize = .small
      spinner.isDisplayedWhenStopped = false
      spinner.translatesAutoresizingMaskIntoConstraints = false
      NSLayoutConstraint.activate([
        spinner.widthAnchor.constraint(equalToConstant: 12),
        spinner.heightAnchor.constraint(equalToConstant: 12),
      ])
      spinner.startAnimation(nil)
      addRow(spinner, to: statusRow)
    }
    let statusLabel = makeLabel(
      FanControlStatusText.text(for: control), font: PanelPalette.text(11),
      color: .secondaryLabelColor)
    addRow(statusLabel, to: statusRow)
    if control.error != nil || control.status.phase == .failed {
      let info = NSButton(
        image: PanelPalette.symbol("info.circle", pointSize: 11) ?? NSImage(),
        target: self, action: #selector(toggleErrorPopover))
      info.isBordered = false
      info.bezelStyle = .inline
      info.toolTip = "查看详情"
      info.setAccessibilityLabel("风扇控制错误详情")
      addRow(info, to: statusRow)
    }
    addRow(makeSpacer(), to: statusRow)
    if control.registrationStatus == .requiresApproval {
      let approve = NSButton(
        title: "去授权", target: self, action: #selector(openApprovalSettings))
      approve.controlSize = .mini
      approve.bezelStyle = .rounded
      addRow(approve, to: statusRow)
    } else if let seconds = control.status.remainingSeconds {
      let remaining = makeLabel(
        "\(max(1, (seconds + 59) / 60)) 分钟后恢复", font: PanelPalette.text(11),
        color: .secondaryLabelColor)
      remainingLabel = remaining
      remaining.setContentHuggingPriority(.required, for: .horizontal)
      addRow(remaining, to: statusRow)
    }
    statusRow.toolTip = control.error ?? control.message

    let stack = makeVStack(spacing: 8)
    addFill(toggleRow, to: stack)
    addFill(statusRow, to: stack)
    contentHost.addSubview(stack)
    pinEdges(stack, to: contentHost)
  }

  private var fanCount: Int { model.powerDetails.knownFanCount ?? 0 }

  /// Updates the "N 分钟后恢复" countdown in place so the 1 s refresh does not rebuild the card.
  private func updateRemainingText(_ control: FanControlModel) {
    guard let seconds = control.status.remainingSeconds else { return }
    remainingLabel?.stringValue = "\(max(1, (seconds + 59) / 60)) 分钟后恢复"
  }

  @objc private func toggleChanged(_ sender: NSSwitch) {
    model.fanControl.setEnabled(
      sender.state == .on, duration: model.preferences.fanDuration)
  }

  @objc private func openFanSetup() { model.onOpenFanSetup?() }

  @objc private func openApprovalSettings() { model.fanControl.openSettings() }

  @objc private func toggleErrorPopover(_ sender: NSButton) {
    if let popover = errorPopover, popover.isShown {
      popover.performClose(nil)
      errorPopover = nil
      return
    }
    guard
      let message = model.fanControl.error
        ?? (model.fanControl.status.phase == .failed ? model.fanControl.message : nil)
    else { return }
    let controller = NSViewController()
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 80))
    let label = makeLabel(message, font: PanelPalette.text(12))
    label.maximumNumberOfLines = 0
    label.preferredMaxLayoutWidth = 252
    container.addSubview(label)
    pinEdges(label, to: container, insets: NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
    controller.view = container
    container.layoutSubtreeIfNeeded()
    controller.preferredContentSize = NSSize(
      width: 280, height: max(60, container.fittingSize.height))
    let popover = NSPopover()
    popover.behavior = .transient
    popover.contentViewController = controller
    popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    errorPopover = popover
  }
}
