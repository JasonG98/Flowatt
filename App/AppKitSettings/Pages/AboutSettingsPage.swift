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
    let scaffold = SettingsPageScaffold(title: "关于", subtitle: "轻量的 macOS 菜单栏监控工具。")

    let icon = NSImageView()
    icon.image = NSApp.applicationIconImage
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.widthAnchor.constraint(equalToConstant: 52).isActive = true
    icon.heightAnchor.constraint(equalToConstant: 52).isActive = true
    icon.setAccessibilityHidden(true)
    let name = NSTextField(labelWithString: "Flowatt")
    name.font = .systemFont(ofSize: 20, weight: .semibold)
    let versionLabel = NSTextField(labelWithString: "版本 \(version) (\(build))")
    versionLabel.font = .systemFont(ofSize: 12)
    versionLabel.textColor = .secondaryLabelColor
    let titleColumn = makeVStack(spacing: 5)
    addRow(name, to: titleColumn)
    addRow(versionLabel, to: titleColumn)
    let header = makeHStack(spacing: 14)
    addRow(icon, to: header)
    addRow(titleColumn, to: header)
    addToColumn(header, scaffold: scaffold)

    addToColumn(SettingsUI.note("无账号、无遥测，不保存监控历史。"), scaffold: scaffold)
    addToColumn(SettingsUI.separator(), scaffold: scaffold)

    let links = makeVStack(spacing: 12)
    addRow(SettingsUI.caption("MIT License"), to: links)
    addRow(linkButton("开源仓库", action: #selector(openRepository)), to: links)
    addRow(
      linkButton("SMC 接口参考：Stats · Serhiy Mytrovtsiy", action: #selector(openStats)),
      to: links)
    addRow(
      SettingsUI.button("许可证与致谢", target: self, action: #selector(openNotices)),
      to: links)
    addRow(SettingsUI.caption("© 2026 Flowatt contributors"), to: links)
    addToColumn(links, scaffold: scaffold)
    view = scaffold.view
  }

  private func addToColumn(_ view: NSView, scaffold: SettingsPageScaffold) {
    scaffold.column.addArrangedSubview(view)
    view.widthAnchor.constraint(equalTo: scaffold.column.widthAnchor).isActive = true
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
    guard let address = Bundle.main.object(forInfoDictionaryKey: "FlowattRepositoryURL") as? String,
      let url = URL(string: address), url.scheme == "https"
    else { return }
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
