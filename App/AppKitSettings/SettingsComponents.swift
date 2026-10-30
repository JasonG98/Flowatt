import AppKit
import Observation

/// Shared building blocks for the AppKit settings window. Mirrors the previous SwiftUI
/// hierarchy: a centered 540 pt column in a scroll view, grouped cards, and label/control rows.
@MainActor
enum SettingsUI {
  static let headingRole = NSAccessibility.Role(rawValue: "AXHeading")
  static let contentWidth: CGFloat = 540
  static let cardCornerRadius: CGFloat = 11

  static func pageTitle(_ text: String) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = .systemFont(ofSize: 22, weight: .semibold)
    field.setAccessibilityRole(headingRole)
    field.setAccessibilityLabel(text)
    return field
  }

  static func subtitle(_ text: String) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = .systemFont(ofSize: 12)
    field.textColor = .secondaryLabelColor
    field.preferredMaxLayoutWidth = contentWidth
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
    field.preferredMaxLayoutWidth = contentWidth
    return field
  }

  static func caption(_ text: String, secondary: Bool = true) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = .systemFont(ofSize: 11)
    field.textColor = secondary ? .secondaryLabelColor : .labelColor
    field.preferredMaxLayoutWidth = contentWidth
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
    let stack = NSStackView(views: [label, NSView(), control])
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.distribution = .fill
    stack.spacing = 16
    stack.edgeInsets = NSEdgeInsets(top: 11, left: 0, bottom: 11, right: 0)
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    label.setContentHuggingPriority(.defaultLow, for: .horizontal)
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
    let card = CardView()
    content.translatesAutoresizingMaskIntoConstraints = false
    card.addSubview(content)
    NSLayoutConstraint.activate([
      content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
      content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -14),
      content.topAnchor.constraint(equalTo: card.topAnchor, constant: 2),
      content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -2),
    ])
    return card
  }

  /// A titled group of rows rendered inside one card.
  static func group(title: String?, rows: [NSView]) -> NSView {
    let rowsStack = NSStackView(views: rows)
    rowsStack.orientation = .vertical
    rowsStack.alignment = .leading
    rowsStack.distribution = .fill
    rowsStack.spacing = 0
    for row in rows where !(row is NSBox) {
      row.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
    }
    let wrapped = card(rowsStack)
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 10
    if let title {
      stack.addArrangedSubview(groupHeader(title))
    }
    stack.addArrangedSubview(wrapped)
    wrapped.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    rowsStack.widthAnchor.constraint(equalTo: wrapped.widthAnchor, constant: -28).isActive = true
    return stack
  }
}

/// Page body: scroll view + top-aligned, centered 540 pt column.
@MainActor
final class SettingsPageScaffold {
  let view: NSView
  let column: NSStackView
  private let filler = NSView()

  init(title: String, subtitle: String? = nil) {
    view = NSView()
    let scroll = NSScrollView()
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.drawsBackground = false
    scroll.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scroll)
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      scroll.topAnchor.constraint(equalTo: view.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])

    let document = FlippedDocumentView()
    document.translatesAutoresizingMaskIntoConstraints = false
    scroll.documentView = document

    column = NSStackView()
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 20
    column.translatesAutoresizingMaskIntoConstraints = false
    document.addSubview(column)

    let headerViews =
      [SettingsUI.pageTitle(title)] + (subtitle.map { [SettingsUI.subtitle($0)] } ?? [])
    let header = NSStackView(views: headerViews)
    header.orientation = .vertical
    header.alignment = .leading
    header.spacing = 6
    column.addArrangedSubview(header)
    header.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true

    // Absorbs any extra vertical space when the viewport is taller than the content, so the
    // title and cards keep their intrinsic heights instead of being stretched by the stack.
    filler.setContentHuggingPriority(.defaultLow, for: .vertical)
    filler.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    column.addArrangedSubview(filler)

    NSLayoutConstraint.activate([
      document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
      document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
      document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
      document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
      document.heightAnchor.constraint(greaterThanOrEqualTo: scroll.contentView.heightAnchor),
      document.heightAnchor.constraint(greaterThanOrEqualTo: column.heightAnchor, constant: 44),
      column.leadingAnchor.constraint(greaterThanOrEqualTo: document.leadingAnchor, constant: 24),
      column.trailingAnchor.constraint(lessThanOrEqualTo: document.trailingAnchor, constant: -24),
      column.centerXAnchor.constraint(equalTo: document.centerXAnchor),
      column.widthAnchor.constraint(lessThanOrEqualToConstant: SettingsUI.contentWidth),
      column.topAnchor.constraint(equalTo: document.topAnchor, constant: 20),
      column.bottomAnchor.constraint(lessThanOrEqualTo: document.bottomAnchor, constant: -24),
    ])
    // Keep the document tall enough for its content when the page scrolls, without
    // forcing the column to stretch when the viewport is taller.
    let hug = document.heightAnchor.constraint(equalTo: column.heightAnchor, constant: 44)
    hug.priority = .defaultLow
    hug.isActive = true
  }

  func addGroup(_ group: NSView) {
    let insertionIndex = max(0, column.arrangedSubviews.count - 1)
    column.insertArrangedSubview(group, at: insertionIndex)
    group.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
  }
}

/// Unflipped scroll documents anchor their content to the bottom; pages must read top-down.
final class FlippedDocumentView: NSView {
  override var isFlipped: Bool { true }
}

/// Card background that follows dark/light appearance, increased contrast and reduce-transparency.
final class CardView: NSView {
  override var wantsUpdateLayer: Bool { true }

  override func updateLayer() {
    applyColors()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
    applyColors()
  }

  private func applyColors() {
    guard let layer else { return }
    layer.cornerRadius = SettingsUI.cardCornerRadius
    layer.cornerCurve = .continuous
    layer.borderWidth = 1
    layer.borderColor = NSColor.separatorColor.cgColor
    let fill = NSColor.controlBackgroundColor
    let alpha: CGFloat = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 1 : 0.55
    layer.backgroundColor = fill.withAlphaComponent(alpha).cgColor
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
