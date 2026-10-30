import AppKit

/// Base class for the four AppKit settings pages.
@MainActor
class SettingsPageController: NSViewController {
  let model: AppModel
  let section: SettingsSection

  init(model: AppModel, section: SettingsSection) {
    self.model = model
    self.section = section
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("not supported") }

  func refresh() {}
}
