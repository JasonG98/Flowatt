import AppKit

// MARK: - Base content controller

/// Replaces the SwiftUI `NSHostingView` previously hosted by `MenuBarPanel`.
///
/// Sizing contract: the root view has a fixed 380 pt width; the controller reports the
/// Auto Layout `fittingSize` back to `MenuBarPanel` (which owns NSPanel placement), replacing
/// the SwiftUI `.onGeometryChange` callback.
///
/// Refresh: `ObservationRefresher` (shared with the AppKit settings window) re-arms observation
/// tracking on the `@Observable` model after every change, so `onStatusChange` stays owned by the
/// menu bar and no extra AppModel callback is needed. A panel being open keeps Phase A's active
/// 1 s cadence, so the panel refreshes at the same rate as the menu bar.
class PanelContentViewController: NSViewController {
  let model: AppModel
  let actions: PanelActions
  var onContentSizeChange: ((NSSize) -> Void)?
  private(set) var panelRootView: PanelRootView!
  private var lastReportedSize = NSSize.zero
  private var refresher: ObservationRefresher?
  /// Structural content changes (error row, interface rows, fan section) require a layout pass;
  /// value-only refreshes skip `layoutSubtreeIfNeeded`/`fittingSize` to keep the 1 s refresh cheap.
  private var needsContentSizeUpdate = true

  init(model: AppModel, actions: PanelActions) {
    self.model = model
    self.actions = actions
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func loadView() {
    let root = PanelRootView()
    panelRootView = root
    root.installContent(buildContent())
    view = root
  }

  /// Subclasses build their content view tree once; `applyModel()` updates it in place.
  func buildContent() -> NSView { NSView() }

  /// Starts the observation-driven refresh loop. Called by `MenuBarPanel` after presenting.
  func startRefreshing() {
    guard refresher == nil else { return }
    let refresher = ObservationRefresher(
      read: { [weak self] in self?.panelRefresh() }, fire: {})
    self.refresher = refresher
    refresher.start()
  }

  func stopRefreshing() {
    refresher?.stop()
    refresher = nil
  }

  /// Subclasses call this when the view hierarchy changes shape (not just values).
  func setNeedsContentSizeUpdate() {
    needsContentSizeUpdate = true
  }

  /// Applies the model and, when the hierarchy changed shape, re-lays out and reports the new
  /// fitting size (replaces the SwiftUI `.onGeometryChange` callback).
  func panelRefresh() {
    applyModel()
    guard needsContentSizeUpdate else { return }
    needsContentSizeUpdate = false
    view.layoutSubtreeIfNeeded()
    let size = view.fittingSize
    guard size.height > 1 else { return }
    if abs(size.height - lastReportedSize.height) > 0.5
      || abs(size.width - lastReportedSize.width) > 0.5
    {
      lastReportedSize = size
      onContentSizeChange?(size)
    }
  }

  /// Subclasses update their labels/views from `model`.
  func applyModel() {}

  /// First control to focus when the user starts keyboard navigation (Tab). Only used when
  /// the system's full keyboard access is enabled, so a normal click-open never shows a focus
  /// ring the SwiftUI panels did not show either.
  var initialFocusView: NSView? {
    firstButton(in: view)
  }

  private func firstButton(in view: NSView) -> NSView? {
    if view is NSButton { return view }
    for subview in view.subviews {
      if let button = firstButton(in: subview) { return button }
    }
    return nil
  }
}
