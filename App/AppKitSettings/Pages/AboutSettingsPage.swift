import AppKit

/// 关于：版本、隐私说明、许可证与致谢入口。
@MainActor
final class AboutSettingsPage: SettingsPageController {
  private var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
  }
  private var build: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
  }

  override func loadView() {
    let scaffold = SettingsPageScaffold(title: "关于")
    let body = makeVStack(spacing: 16)

    let icon = NSImageView()
    icon.image = NSApp.applicationIconImage
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.widthAnchor.constraint(equalToConstant: 48).isActive = true
    icon.heightAnchor.constraint(equalToConstant: 48).isActive = true
    icon.setAccessibilityHidden(true)
    let name = NSTextField(labelWithString: "Flowatt")
    name.font = .systemFont(ofSize: 17, weight: .semibold)
    let versionLabel = NSTextField(labelWithString: "版本 \(version) (\(build))")
    versionLabel.font = .systemFont(ofSize: 12)
    versionLabel.textColor = .secondaryLabelColor
    let titleColumn = makeVStack(spacing: 5)
    addRow(name, to: titleColumn)
    addRow(versionLabel, to: titleColumn)
    let header = makeHStack(spacing: 14)
    addRow(icon, to: header)
    addRow(titleColumn, to: header)
    addRow(makeSpacer(), to: header)
    addFill(header, to: body)

    addFill(
      SettingsUI.note("轻量的 macOS 菜单栏监控工具。\n无账号、无遥测，不保存监控历史。"), to: body)
    addFill(SettingsUI.separator(), to: body)

    let links = makeHStack(spacing: 16)
    addRow(
      SettingsUI.button("许可证与致谢", target: self, action: #selector(openNotices)),
      to: links)
    if Self.repositoryURL() != nil {
      addRow(linkButton("开源仓库", action: #selector(openRepository)), to: links)
    }
    addRow(linkButton("Stats 项目", action: #selector(openStats)), to: links)
    addRow(makeSpacer(), to: links)
    addFill(links, to: body)
    addFill(SettingsUI.caption("MIT License · © 2026 Flowatt contributors"), to: body)
    scaffold.addGroup(body)
    view = scaffold.view
  }

  static func repositoryURL(
    from address: String? = Bundle.main.object(forInfoDictionaryKey: "FlowattRepositoryURL")
      as? String
  ) -> URL? {
    guard let address, let url = URL(string: address), url.scheme == "https",
      let host = url.host, !host.isEmpty
    else { return nil }
    return url
  }

  private func linkButton(_ title: String, action: Selector) -> NSButton {
    let button = NSButton(title: title, target: self, action: action)
    button.bezelStyle = .inline
    button.isBordered = false
    button.contentTintColor = .linkColor
    button.controlSize = .small
    button.setAccessibilityLabel(title)
    return button
  }

  @objc private func openRepository() {
    guard let url = Self.repositoryURL() else { return }
    NSWorkspace.shared.open(url)
  }

  @objc private func openStats() {
    NSWorkspace.shared.open(URL(string: "https://github.com/exelban/stats")!)
  }

  @objc private func openNotices() {
    if let url = Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md") {
      NSWorkspace.shared.open(url)
    }
  }
}
