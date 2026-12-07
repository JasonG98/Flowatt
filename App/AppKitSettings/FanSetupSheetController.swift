import AppKit

/// Sheet window that closes on Escape.
final class FanSetupSheetWindow: NSWindow {
  var onCancel: (() -> Void)?
  override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// 风扇三步指引：准备签名版本、允许后台助手、确认风扇响应。
@MainActor
final class FanSetupSheetController: NSWindowController {
  private let control: FanControlModel
  private weak var appWindow: NSWindow?
  private let signButton = NSButton(title: "启用风扇控制…", target: nil, action: nil)
  private let signError = NSTextField(wrappingLabelWithString: "")
  var onDismiss: (() -> Void)?

  init(control: FanControlModel, parent: NSWindow) {
    self.control = control
    self.appWindow = parent
    let window = FanSetupSheetWindow(
      contentRect: NSRect(x: 0, y: 0, width: 540, height: 570),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "设置风扇控制"
    super.init(window: window)
    window.contentView = makeContent()
    window.onCancel = { [weak self] in self?.closeSheet() }
  }

  required init?(coder: NSCoder) { fatalError("not supported") }

  func present() {
    guard let window, let appWindow, appWindow.attachedSheet == nil else { return }
    appWindow.beginSheet(window)
    window.makeKey()
  }

  private func closeSheet() {
    guard let window, let appWindow = window.sheetParent else { return }
    appWindow.endSheet(window)
    onDismiss?()
  }

  private func makeContent() -> NSView {
    let content = NSView()

    let header = makeVStack(spacing: 7)
    addRow(SettingsUI.pageTitle("设置风扇控制"), to: header)
    addRow(
      SettingsUI.subtitle("风扇助手需要管理员权限。签名用于确认控制命令来自你的 Flowatt。"),
      to: header)
    content.addSubview(header)

    let steps = makeStepsView()
    let document = FlippedDocumentView()
    let scroll = SettingsUI.scrollView(document: document)
    document.addSubview(steps)
    // A short sheet still fills the clip view, so the page never floats above empty scroll space.
    document.heightAnchor.constraint(
      greaterThanOrEqualTo: scroll.contentView.heightAnchor
    ).isActive = true
    content.addSubview(scroll)

    let footerNote = SettingsUI.caption("准备期间，网速与功率监控可照常使用。")
    let completeButton = SettingsUI.button("完成", target: self, action: #selector(closeSheetAction))
    completeButton.keyEquivalent = "\r"
    completeButton.keyEquivalentModifierMask = []
    completeButton.setAccessibilityLabel("完成")
    let footer = makeHStack(spacing: 10)
    addRow(footerNote, to: footer)
    addRow(makeSpacer(), to: footer)
    addRow(completeButton, to: footer)
    content.addSubview(footer)

    let headerSeparator = SettingsUI.separator()
    headerSeparator.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(headerSeparator)
    let footerSeparator = SettingsUI.separator()
    footerSeparator.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(footerSeparator)

    NSLayoutConstraint.activate([
      header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
      header.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
      header.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),

      headerSeparator.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      headerSeparator.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      headerSeparator.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),

      scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      scroll.topAnchor.constraint(equalTo: headerSeparator.bottomAnchor),
      scroll.bottomAnchor.constraint(equalTo: footerSeparator.topAnchor, constant: -8),

      footerSeparator.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      footerSeparator.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      footerSeparator.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),

      footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
      footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
      footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),

      steps.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 24),
      steps.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -24),
      steps.topAnchor.constraint(equalTo: document.topAnchor, constant: 24),
      steps.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -24),
    ])
    return content
  }

  private func makeStepsView() -> NSStackView {
    signButton.setAccessibilityLabel("启用风扇控制")
    signButton.bezelStyle = .rounded
    signButton.controlSize = .small
    signButton.target = self
    signButton.action = #selector(signLocally)
    signError.font = .systemFont(ofSize: 11)
    signError.textColor = .systemRed
    signError.isHidden = true
    signError.setAccessibilityLabel("签名失败原因")
    let steps = makeVStack(spacing: 22)
    addRow(stepOne(), to: steps)
    addRow(stepTwo(), to: steps)
    addRow(stepThree(), to: steps)
    for step in steps.arrangedSubviews {
      step.widthAnchor.constraint(equalTo: steps.widthAnchor).isActive = true
    }
    return steps
  }

  private func stepOne() -> NSView {
    var views: [NSView] = []
    if control.hasCertificate {
      views.append(SettingsUI.note("当前应用已有本地证书签名。"))
    } else {
      views.append(
        SettingsUI.note(
          "点击下方按钮，Flowatt 会在本机创建一张自签名证书（仅此 Mac 有效，不能分发或公证），并用它签名自己，然后自动重启。"))
      views.append(SettingsUI.note("不需要 Apple 开发者账号或 Xcode。私钥只保存在这台 Mac 的钥匙串中。"))
      views.append(signButton)
      views.append(signError)
      views.append(
        SettingsUI.caption("应用需位于你拥有写权限的位置；Homebrew 安装的 /Applications/Flowatt.app 满足该条件。"))
    }
    return step(number: 1, title: "启用本地签名", complete: control.hasCertificate, content: views)
  }

  private func stepTwo() -> NSView {
    var views: [NSView] = [
      SettingsUI.note(
        "在签名版本中开启“最大风扇转速”，按提示前往系统设置 → 通用 → 登录项与扩展，允许 Flowatt 后台助手。")
    ]
    if control.hasCertificate && control.registrationStatus == .requiresApproval {
      views.append(
        SettingsUI.button("打开系统设置…", target: self, action: #selector(openHelperSettings)))
    }
    return step(
      number: 2, title: "允许后台助手", complete: control.registrationStatus == .enabled,
      content: views)
  }

  private func stepThree() -> NSView {
    step(
      number: 3, title: "确认风扇响应", complete: false,
      content: [
        SettingsUI.note("批准后返回 Flowatt，观察实际转速。默认全速运行 15 分钟后恢复自动，也可随时关闭开关。"),
        SettingsUI.note("签名和授权完成后，是否支持控制仍以这台 Mac 的实际响应为准。"),
      ])
  }

  private func step(number: Int, title: String, complete: Bool, content: [NSView]) -> NSView {
    let badge: NSView
    if complete {
      let image = NSImageView()
      image.image = NSImage(
        systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "已完成")
      image.contentTintColor = .systemGreen
      badge = image
    } else {
      let label = NSTextField(labelWithString: "\(number)")
      label.font = .systemFont(ofSize: 15, weight: .medium)
      label.textColor = .secondaryLabelColor
      badge = label
    }
    badge.widthAnchor.constraint(equalToConstant: 22).isActive = true
    badge.setAccessibilityLabel(complete ? "已完成" : "步骤 \(number)")

    let heading = SettingsUI.note(title, secondary: false)
    heading.font = .systemFont(ofSize: 13, weight: .semibold)
    heading.setAccessibilityRole(SettingsUI.headingRole)
    let column = makeVStack(spacing: 9)
    addFill(heading, to: column)
    for view in content {
      if let text = view as? NSTextField {
        if text !== signError { text.textColor = .secondaryLabelColor }
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addFill(text, to: column)
      } else {
        // Actions keep their natural width; only explanatory text spans the step column.
        addRow(view, to: column)
      }
    }
    heading.textColor = .labelColor
    let row = NSView()
    row.translatesAutoresizingMaskIntoConstraints = false
    badge.translatesAutoresizingMaskIntoConstraints = false
    row.addSubview(badge)
    row.addSubview(column)
    NSLayoutConstraint.activate([
      badge.leadingAnchor.constraint(equalTo: row.leadingAnchor),
      badge.topAnchor.constraint(equalTo: row.topAnchor),
      column.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 12),
      column.trailingAnchor.constraint(equalTo: row.trailingAnchor),
      column.topAnchor.constraint(equalTo: row.topAnchor),
      column.bottomAnchor.constraint(equalTo: row.bottomAnchor),
    ])
    return row
  }

  @objc private func signLocally() {
    signButton.isEnabled = false
    signButton.title = "正在签名…"
    signError.stringValue = ""
    signError.isHidden = true
    Task {
      await control.signLocallyAndRelaunch()
      // Reached only on failure: success relaunches the app and ends this process.
      signError.stringValue = control.error ?? ""
      signError.isHidden = signError.stringValue.isEmpty
      signButton.title = "启用风扇控制…"
      signButton.isEnabled = true
    }
  }

  @objc private func openHelperSettings() { control.openSettings() }

  @objc private func closeSheetAction() { closeSheet() }
}
