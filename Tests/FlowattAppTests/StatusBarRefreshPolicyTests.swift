import Foundation
import Testing

@testable import Flowatt

// Menu-bar content updates are adaptive: 1 s while active/panel open, 2 s while idle.
// Sampling cadence (1 s network / 2 s power) is deliberately not part of this policy.

@Test @MainActor func activeContextUsesOneSecondInterval() {
  #expect(StatusBarRefreshPolicy.interval(isActive: true, panelOpen: false) == 1)
  #expect(StatusBarRefreshPolicy.interval(isActive: false, panelOpen: true) == 1)
  #expect(StatusBarRefreshPolicy.interval(isActive: true, panelOpen: true) == 1)
}

@Test @MainActor func backgroundIdleUsesTwoSecondInterval() {
  #expect(StatusBarRefreshPolicy.interval(isActive: false, panelOpen: false) == 2)
}

@Test @MainActor func shouldRefreshRespectsAdaptiveInterval() {
  // App active: one second.
  #expect(
    !StatusBarRefreshPolicy.shouldRefresh(
      lastUpdate: 10, now: 10.5, isActive: true, panelOpen: false))
  #expect(
    StatusBarRefreshPolicy.shouldRefresh(
      lastUpdate: 10, now: 11, isActive: true, panelOpen: false))

  // A visible panel keeps the fast cadence even if the app itself is not active.
  #expect(
    !StatusBarRefreshPolicy.shouldRefresh(
      lastUpdate: 10, now: 10.5, isActive: false, panelOpen: true))
  #expect(
    StatusBarRefreshPolicy.shouldRefresh(
      lastUpdate: 10, now: 11, isActive: false, panelOpen: true))

  // Idle background: two seconds, so the menu bar lags at most one extra second.
  #expect(
    !StatusBarRefreshPolicy.shouldRefresh(
      lastUpdate: 10, now: 11.5, isActive: false, panelOpen: false))
  #expect(
    StatusBarRefreshPolicy.shouldRefresh(
      lastUpdate: 10, now: 12, isActive: false, panelOpen: false))

  // The first tick after launch has no previous update and must write immediately.
  #expect(
    StatusBarRefreshPolicy.shouldRefresh(
      lastUpdate: -.infinity, now: 5, isActive: false, panelOpen: false))
}

@Test @MainActor func transitioningIntoActiveStateRefreshesImmediately() {
  #expect(StatusBarRefreshPolicy.becameActive(from: false, to: true))
  #expect(!StatusBarRefreshPolicy.becameActive(from: true, to: true))
  #expect(!StatusBarRefreshPolicy.becameActive(from: false, to: false))
  // Going back to idle does not need an extra write; the throttle simply widens.
  #expect(!StatusBarRefreshPolicy.becameActive(from: true, to: false))
}
