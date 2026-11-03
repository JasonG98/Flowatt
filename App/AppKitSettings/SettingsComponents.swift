import AppKit
import Observation

/// Shared native settings layout: a full-width column capped at 540 pt, grouped rows,
/// and trailing controls. All pages share the same margins and row height.
@MainActor
enum SettingsUI {
  static let headingRole = NSAccessibility.Role(rawValue: "AXHeading")
  static let contentWidth: CGFloat = 540
  static let pageInset: CGFloat = 24
  static let cardCornerRadius: CGFloat = 11

  static func pageTitle(_ text: String) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = .systemFont(ofSize: 20, weight: .semibold)
    field.setAccessibilityRole(headingRole)
    field.setAccessibilityLabel(text)
    return field
  }

  static func subtitle(_ text: String) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = .systemFont(ofSize: 12)
    field.textColor = .secondaryLabelColor
    return field
  }

  static func groupHeader(_ text: String) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = .systemFont(ofSize: 12, weight: .medium)
    field.textColor = .secondaryLabelColor
    field.setAccessibilityRole(headingRole)
    field.setAccessibilityLabel(text)
    return field
  }

  static func rowLabel(_ text: String) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = .systemFont(ofSize: 13)
    field.lineBreakMode = .byWordWrapping
    field.maximumNumberOfLines = 2
    return field
  }

  static func note(_ text: String, secondary: Bool = true) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = .systemFont(ofSize: 12)
    field.textColor = secondary ? .secondaryLabelColor : .labelColor
    return field
  }

  static func caption(_ text: String, secondary: Bool = true) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = .systemFont(ofSize: 11)
    field.textColor = secondary ? .secondaryLabelColor : .labelColor
    return field
  }

  static func button(_ title: String, target: AnyObject?, action: Selector?) -> NSButton {
    let button = NSButton(title: title, target: target, action: action)
    button.bezelStyle = .rounded
    button.controlSize = .small
    button.setAccessibilityLabel(title)
    return button
  }

  static func switchControl(
    _ title: String, target: AnyObject?, action: Selector?
  ) -> NSSwitch {
    let control = NSSwitch()
    control.controlSize = .small
    control.target = target
    control.action = action
    control.setAccessibilityLabel(title)
    return control
  }

  static func popup(
    _ title: String, target: AnyObject?, action: Selector?
  ) -> NSPopUpButton {
    let popup = NSPopUpButton(frame: .zero, pullsDown: false)
    popup.controlSize = .regular
    popup.target = target
    popup.action = action
    popup.setAccessibilityLabel(title)
    return popup
  }

  /// A horizontal settings row: label on the left, control on the right, optional tooltip.
  static func row(_ title: String, control: NSView, help: String? = nil) -> NSView {
    let label = rowLabel(title)
    let stack = makeHStack(spacing: 16)
    stack.distribution = .fill
    stack.edgeInsets = NSEdgeInsets(top: 10, left: 0, bottom: 10, right: 0)
    addRow(label, to: stack)
    addRow(makeSpacer(), to: stack)
    addRow(control, to: stack)
    stack.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    control.setContentHuggingPriority(.required, for: .horizontal)
    control.setContentCompressionResistancePriority(.required, for: .horizontal)
    if let help {
      stack.toolTip = help
      control.toolTip = help
      control.setAccessibilityHelp(help)
    }
    // The switch/popup carries the row title for VoiceOver; the visual label stays decorative.
    if control is NSControl {
      label.setAccessibilityElement(false)
      control.setAccessibilityLabel(title)
    }
    return stack
  }

  static func separator() -> NSBox {
    let box = NSBox()
    box.boxType = .separator
    return box
  }

  static func card(_ content: NSView) -> NSView {
    let card = CardView(frame: .zero)
    card.addSubview(content)
    pinEdges(content, to: card, insets: NSEdgeInsets(top: 2, left: 14, bottom: 2, right: 14))
    return card
  }

  /// A titled group of rows rendered inside one card.
  static func group(title: String?, rows: [NSView]) -> NSView {
    let rowsStack = makeVStack(spacing: 0)
    rowsStack.distribution = .fill
    for row in rows { addFill(row, to: rowsStack) }
    let wrapped = card(rowsStack)
    let stack = makeVStack(spacing: 10)
    if let title {
      addRow(groupHeader(title), to: stack)
    }
    addRow(wrapped, to: stack)
    wrapped.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    return stack
  }

  /// Scroll view for settings surfaces. Automatic content insets are disabled because the
  /// safe-area constraint already accounts for the toolbar; otherwise short pages acquire an
  /// empty scroll range.
  static func scrollView() -> NSScrollView {
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.hasHorizontalScroller = false
    scroll.automaticallyAdjustsContentInsets = false
    scroll.drawsBackground = false
    scroll.translatesAutoresizingMaskIntoConstraints = false
    return scroll
  }

  /// Scroll view whose document fills the clip view horizontally, so the page reads top-down.
  static func scrollView(document: NSView) -> NSScrollView {
    let scroll = scrollView()
    document.translatesAutoresizingMaskIntoConstraints = false
    scroll.documentView = document
    NSLayoutConstraint.activate([
      document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
      document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
      document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
      document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
    ])
    return scroll
  }
}

/// A top-aligned page that fills the detail pane up to 540 pt. Only the content determines
/// the document height; short pages must not acquire a scroll range from window chrome.
@MainActor
final class SettingsPageScaffold {
  let view: NSView
  let column: NSStackView

  init(title: String) {
    view = NSView()
    let document = FlippedDocumentView()
    let scroll = SettingsUI.scrollView(document: document)
    view.addSubview(scroll)
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])

    column = makeVStack(spacing: 24)
    document.addSubview(column)
    addFill(SettingsUI.pageTitle(title), to: column)

    let inset = SettingsUI.pageInset
    NSLayoutConstraint.activate([
      column.leadingAnchor.constraint(
        greaterThanOrEqualTo: document.leadingAnchor, constant: inset),
      column.trailingAnchor.constraint(
        lessThanOrEqualTo: document.trailingAnchor, constant: -inset),
      column.centerXAnchor.constraint(equalTo: document.centerXAnchor),
      column.widthAnchor.constraint(lessThanOrEqualToConstant: SettingsUI.contentWidth),
      column.topAnchor.constraint(equalTo: document.topAnchor, constant: inset),
      column.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -inset),
    ])
    // Prefer filling the available width, yielding only to the maximum on wider windows.
    // A maximum alone lets each page collapse to its controls' intrinsic widths.
    let fillWidth = column.widthAnchor.constraint(
      equalTo: document.widthAnchor, constant: -2 * inset)
    fillWidth.priority = NSLayoutConstraint.Priority(999)
    fillWidth.isActive = true
  }

  func addGroup(_ group: NSView) {
    addFill(group, to: column)
  }
}

/// Unflipped scroll documents anchor their content to the bottom; pages must read top-down.
final class FlippedDocumentView: NSView {
  override var isFlipped: Bool { true }
}

/// Card background that follows dark/light appearance, increased contrast and reduce-transparency.
final class CardView: AppearanceAwareView {
  override var wantsUpdateLayer: Bool { true }

  override func updateLayer() {
    applyLayerColors()
  }

  override func applyLayerColors() {
    guard let layer else { return }
    let alpha: CGFloat = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 1 : 0.55
    layer.cornerRadius = SettingsUI.cardCornerRadius
    layer.cornerCurve = .continuous
    layer.borderWidth = 1
    applyResolvedLayerColors(
      background: NSColor.controlBackgroundColor.withAlphaComponent(alpha),
      border: NSColor.separatorColor)
  }
}

/// Re-arms observation tracking after each change and refreshes the AppKit controls.
@MainActor
final class ObservationRefresher {
  private var active = true
  private let read: () -> Void
  private let fire: () -> Void

  init(read: @escaping () -> Void, fire: @escaping () -> Void) {
    self.read = read
    self.fire = fire
  }

  func start() {
    active = true
    arm()
  }

  func stop() { active = false }

  private func arm() {
    withObservationTracking { [read] in
      read()
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in
        guard let self, self.active else { return }
        self.fire()
        self.arm()
      }
    }
  }
}
