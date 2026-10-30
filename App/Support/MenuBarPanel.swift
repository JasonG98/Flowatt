import AppKit

private final class FloatingPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  var dismiss: (() -> Void)?
  override func cancelOperation(_ sender: Any?) { dismiss?() }
}

/// Menu-bar detail panel host.
///
/// Phase B2 replaced the SwiftUI `NSHostingView` with AppKit content controllers:
/// - content: `panel.contentViewController = controller` instead of `panel.contentView = hosting`;
/// - sizing: `controller.onContentSizeChange` + `view.fittingSize` instead of
///   `NSHostingView.fittingSize` + SwiftUI `.onGeometryChange`;
/// - refresh: the controllers observe the model through `ObservationRefresher`, so the panel
///   content update path is independent of the menu-bar `onStatusChange` callback.
///
/// Panel placement, dismissal (outside click / Esc / screen change) and the key-window behavior
/// are unchanged from the SwiftUI implementation.
final class MenuBarPanel {
  private var panel: FloatingPanel?
  private var globalMonitor: Any?
  private var localMonitor: Any?
  private weak var anchor: NSStatusBarButton?
  private let model: AppModel
  private var presentationTask: Task<Void, Never>?
  private weak var contentController: PanelContentViewController?
  var isOpen: Bool { panel?.isVisible == true || presentationTask != nil }
  init(model: AppModel) { self.model = model }

  func show(
    kind: PanelKind, relativeTo button: NSStatusBarButton, settings: @escaping () -> Void,
    about: @escaping () -> Void, quit: @escaping () -> Void
  ) {
    close()
    guard button.window != nil else { return }
    anchor = button
    model.openPanel(kind)
    installDismissMonitors()
    if kind == .power {
      presentationTask = Task { [weak self, weak button] in
        guard let self, let button else { return }
        await model.preparePowerPanel()
        guard !Task.isCancelled, model.visiblePanel == .power, button.window != nil else { return }
        presentationTask = nil
        present(kind: kind, settings: settings, about: about, quit: quit)
      }
    } else {
      present(kind: kind, settings: settings, about: about, quit: quit)
    }
  }

  private func present(
    kind: PanelKind, settings: @escaping () -> Void,
    about: @escaping () -> Void, quit: @escaping () -> Void
  ) {
    let actions = PanelActions(settings: settings, about: about, quit: quit)
    let controller: PanelContentViewController
    switch kind {
    case .network:
      controller = NetworkPanelViewController(model: model, actions: actions)
    case .power:
      controller = PowerPanelViewController(model: model, actions: actions)
    }
    let panel = FloatingPanel(
      contentRect: NSRect(x: 0, y: 0, width: PanelMetrics.width, height: 1),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.level = .popUpMenu
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.isReleasedWhenClosed = false
    panel.contentViewController = controller
    panel.dismiss = { [weak self] in self?.close() }
    self.panel = panel
    contentController = controller
    controller.onContentSizeChange = { [weak self] size in self?.resize(to: size) }
    controller.panelRefresh()
    resize(to: controller.view.fittingSize)
    panel.makeKeyAndOrderFront(nil)
    // Tab traversal uses AppKit's automatic key view loop; seed the first control so keyboard
    // users can tab through the footer/controls, but only when the system supports it.
    if NSApp.isFullKeyboardAccessEnabled, let focus = controller.initialFocusView {
      panel.makeFirstResponder(focus)
    }
    controller.startRefreshing()
  }

  private func installDismissMonitors() {
    globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.close() }
    }
    localMonitor = NSEvent.addLocalMonitorForEvents(matching: [
      .leftMouseDown, .rightMouseDown, .keyDown,
    ]) { [weak self] event in
      let handled = MainActor.assumeIsolated {
        guard let self else { return false }
        if event.type == .keyDown && event.keyCode == 53 {
          self.close()
          return true
        }
        if event.type != .keyDown && event.window !== self.panel
          && event.window !== self.anchor?.window
        {
          self.close()
        }
        return false
      }
      return handled ? nil : event
    }
  }

  private func resize(to size: NSSize) {
    guard let panel, let button = anchor, let window = button.window, size.height > 1 else {
      return
    }
    let anchorFrame = window.convertToScreen(button.convert(button.bounds, to: nil))
    let visible =
      (window.screen ?? NSScreen.main)?.visibleFrame
      ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
    let width = ceil(size.width)
    let height = ceil(size.height)
    let x = min(max(anchorFrame.midX - width / 2, visible.minX + 8), visible.maxX - width - 8)
    let y = max(visible.minY + 8, anchorFrame.minY - height - 6)
    let frame = NSRect(x: x, y: y, width: width, height: height)
    if panel.frame != frame {
      panel.setFrame(frame, display: true)
      panel.contentViewController?.view.layoutSubtreeIfNeeded()
      panel.invalidateShadow()
    }
  }

  func close() {
    presentationTask?.cancel()
    presentationTask = nil
    if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
    if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    globalMonitor = nil
    localMonitor = nil
    contentController?.stopRefreshing()
    panel?.orderOut(nil)
    panel?.contentViewController = nil
    panel = nil
    contentController = nil
    model.visiblePanel = nil
    anchor = nil
  }
}
