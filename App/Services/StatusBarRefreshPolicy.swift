import Foundation

/// Adaptive cadence for menu-bar content updates.
///
/// Sampling keeps its own cadence (network default 1 s, power default 2 s); only the AppKit
/// status-item writes are throttled. A panel being open or the app being active refreshes the
/// menu bar every second, background idle refreshes every two seconds, so idle numbers lag by
/// at most one second compared with the active state.
struct StatusBarRefreshPolicy: Equatable {
  static let activeInterval: TimeInterval = 1
  static let idleInterval: TimeInterval = 2

  /// - Parameters:
  ///   - isActive: `NSApp.isActive` (a panel being open also counts as active content).
  ///   - panelOpen: a detail panel is currently visible.
  static func interval(isActive: Bool, panelOpen: Bool) -> TimeInterval {
    isActive || panelOpen ? activeInterval : idleInterval
  }

  /// True when the adaptive interval since `lastUpdate` has elapsed. A `-infinity` last update
  /// (no refresh yet) always passes on the first tick.
  static func shouldRefresh(
    lastUpdate: TimeInterval, now: TimeInterval, isActive: Bool, panelOpen: Bool
  ) -> Bool {
    now - lastUpdate >= interval(isActive: isActive, panelOpen: panelOpen)
  }

  /// A switch into the active state refreshes immediately instead of waiting for the interval,
  /// so opening a panel or activating the app cannot show a stale menu-bar value for up to 1 s.
  static func becameActive(from previousActive: Bool, to active: Bool) -> Bool {
    active && !previousActive
  }
}
