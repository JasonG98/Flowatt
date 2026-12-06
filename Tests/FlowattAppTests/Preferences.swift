import Foundation

@testable import Flowatt

@MainActor func withTestPreferences(
  _ content: MenuBarContent, test: (Preferences) async -> Void
) async {
  let domain = "FlowattTests.\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: domain)!
  defer { defaults.removePersistentDomain(forName: domain) }
  let preferences = Preferences(defaults: defaults)
  preferences.menuBarContent = content
  await test(preferences)
}
