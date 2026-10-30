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
  private let buildCommand = "./script/build_and_run.sh --fan-control --build-only"
  private let copyButton = NSButton(title: "复制构建命令", target: nil, action: nil)
  private let errorLabel = NSTextField(wrappingLabelWithString: "")
  private var steps = NSStackView()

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
    guard let window, let appWindow else { return }
    appWindow.beginSheet(window)
    window.makeKey()
  }

  private func closeSheet() {
    guard let window, let appWindow else { return }
    appWindow.endSheet(window)
  }

  private func makeContent() -> NSView {
    let content = NSView()

    let title = NSTextField(labelWithString: "设置风扇控制")
    title.font = .systemFont(ofSize: 22, weight: .semibold)
    title.setAccessibilityRole(SettingsUI.headingRole)
    title.setAccessibilityLabel("设置风扇控制")
    let subtitle = SettingsUI.subtitle(
      "风扇助手需要管理员权限。签名用于确认控制命令来自你的 Flowatt。")
    let header = NSStackView(views: [title, subtitle])
    header.orientation = .vertical
    header.alignment = .leading
    header.spacing = 7
    header.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(header)

    steps.orientation = .vertical
    steps.alignment = .leading
    steps.spacing = 22
    steps.translatesAutoresizingMaskIntoConstraints = false
    rebuildSteps()

    let document = FlippedDocumentView()
    document.translatesAutoresizingMaskIntoConstraints = false
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.drawsBackground = false
    scroll.translatesAutoresizingMaskIntoConstraints = false
    scroll.documentView = document
    document.addSubview(steps)
    content.addSubview(scroll)

    errorLabel.font = .systemFont(ofSize: 12)
    errorLabel.textColor = .secondaryLabelColor
    errorLabel.isHidden = true
    errorLabel.translatesAutoresizingMaskIntoConstraints = false

    let footerNote = SettingsUI.caption("准备期间，网速与功率监控可照常使用。")
    let completeButton = SettingsUI.button("完成", target: self, action: #selector(closeSheetAction))
    completeButton.keyEquivalent = "\r"
    completeButton.keyEquivalentModifierMask = []
    completeButton.setAccessibilityLabel("完成")
    let footer = NSStackView(views: [footerNote, NSView(), completeButton])
    footer.orientation = .horizontal
    footer.alignment = .centerY
    footer.spacing = 10
    footer.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(footer)

    let headerSeparator = SettingsUI.separator()
    headerSeparator.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(headerSeparator)
    let footerSeparator = SettingsUI.separator()
    footerSeparator.translatesAutoresizingMaskIntoConstraints = false
    content.addSubview(footerSeparator)
    content.addSubview(errorLabel)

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
      scroll.bottomAnchor.constraint(equalTo: errorLabel.topAnchor, constant: -8),

      errorLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
      errorLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
      errorLabel.bottomAnchor.constraint(equalTo: footerSeparator.topAnchor, constant: -10),

      footerSeparator.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      footerSeparator.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      footerSeparator.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -12),

      footer.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
      footer.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
      footer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),

      document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
      document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
      document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
      document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
      document.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor),
      document.heightAnchor.constraint(greaterThanOrEqualTo: steps.heightAnchor, constant: 48),

      steps.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: 24),
      steps.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -24),
      steps.topAnchor.constraint(equalTo: document.topAnchor, constant: 24),
      steps.bottomAnchor.constraint(lessThanOrEqualTo: document.bottomAnchor, constant: -24),
    ])
    return content
  }

  private func rebuildSteps() {
    for subview in steps.arrangedSubviews {
      steps.removeArrangedSubview(subview)
      subview.removeFromSuperview()
    }
    let copyRow = NSButton(title: "复制构建命令", target: self, action: #selector(copyCommand))
    copyRow.bezelStyle = .rounded
    copyRow.controlSize = .small
    copyButton.setAccessibilityLabel("复制构建命令")
    copyButton.bezelStyle = .rounded
    copyButton.controlSize = .small
    copyButton.target = self
    copyButton.action = #selector(copyCommand)

    steps.addArrangedSubview(stepOne(copyButton: copyButton))
    steps.addArrangedSubview(stepTwo())
    steps.addArrangedSubview(stepThree())
    for step in steps.arrangedSubviews {
      step.widthAnchor.constraint(equalTo: steps.widthAnchor).isActive = true
    }
  }

  private func stepOne(copyButton: NSButton) -> NSView {
    var views: [NSView] = []
    if control.hasCertificate {
      views.append(SettingsUI.note("当前应用已有证书签名。"))
    } else {
      views.append(
        SettingsUI.note(
          "打开 Xcode 的 Settings → Apple Accounts，登录账号。在 Manage Certificates 中点 ＋，创建 Apple Development 证书。"
        ))
      views.append(SettingsUI.button("打开 Xcode", target: self, action: #selector(openXcode)))
      views.append(
        SettingsUI.note("然后在 Flowatt 源码目录运行下方命令。只有一个合适的证书时会自动选择；多个证书时会提示你选择。"))
      let command = NSTextField(labelWithString: buildCommand)
      command.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
      command.isSelectable = true
      command.setAccessibilityLabel("构建命令")
      views.append(command)
      views.append(copyButton)
      views.append(SettingsUI.caption("构建后打开 dist/Flowatt.app，并将它保留在固定位置。"))
    }
    return step(number: 1, title: "准备签名版本", complete: control.hasCertificate, content: views)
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
    var columnViews: [NSView] = [heading]
    columnViews.append(contentsOf: content)
    let column = NSStackView(views: columnViews)
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 9
    for view in column.arrangedSubviews {
      if view is NSTextField { (view as? NSTextField)?.textColor = .secondaryLabelColor }
      view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
    }
    (columnViews.first as? NSTextField)?.textColor = .labelColor
    let row = NSStackView(views: [badge, column])
    row.orientation = .horizontal
    row.alignment = .top
    row.spacing = 12
    return row
  }

  @objc private func copyCommand() {
    NSPasteboard.general.clearContents()
    _ = NSPasteboard.general.setString(buildCommand, forType: .string)
    copyButton.title = "已复制构建命令"
    copyButton.setAccessibilityLabel("已复制构建命令")
  }

  @objc private func openHelperSettings() { control.openSettings() }

  @objc private func closeSheetAction() { closeSheet() }

  @objc private func openXcode() {
    errorLabel.isHidden = true
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode")
    else {
      showError("未找到 Xcode，请安装后按上方步骤准备证书。")
      return
    }
    Task {
      do {
        _ = try await NSWorkspace.shared.openApplication(
          at: url, configuration: NSWorkspace.OpenConfiguration())
      } catch {
        self.showError("无法打开 Xcode：\(error.localizedDescription)")
      }
    }
  }

  private func showError(_ message: String) {
    errorLabel.stringValue = message
    errorLabel.isHidden = false
  }
}
