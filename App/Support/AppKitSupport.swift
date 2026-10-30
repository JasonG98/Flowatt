import AppKit

// MARK: - Layout builders
//
// Generic AppKit building blocks shared by the menu-bar detail panels (`App/Support/Panel`) and
// the settings window (`App/AppKitSettings`). Domain-specific palettes, fonts and metrics stay in
// `PanelPalette` (panels) and `SettingsUI` (settings window).

func makeLabel(
  _ text: String = "", font: NSFont, color: NSColor = .labelColor,
  alignment: NSTextAlignment = .left
) -> NSTextField {
  let field = NSTextField(labelWithString: text)
  field.font = font
  field.textColor = color
  field.alignment = alignment
  field.lineBreakMode = .byTruncatingTail
  field.translatesAutoresizingMaskIntoConstraints = false
  return field
}

/// SF Symbol image at `pointSize`; nil when the symbol name is unavailable.
func makeSymbolImage(
  _ name: String, pointSize: CGFloat, weight: NSFont.Weight = .medium
) -> NSImage? {
  let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
  return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
    .withSymbolConfiguration(configuration)
}

func makeSymbolView(
  _ name: String, pointSize: CGFloat, weight: NSFont.Weight = .medium,
  color: NSColor? = nil
) -> NSImageView {
  let view = NSImageView()
  view.image = makeSymbolImage(name, pointSize: pointSize, weight: weight)
  view.imageScaling = .scaleProportionallyDown
  view.translatesAutoresizingMaskIntoConstraints = false
  if let color { view.contentTintColor = color }
  return view
}

func makeSpacer() -> NSView {
  let view = NSView()
  view.translatesAutoresizingMaskIntoConstraints = false
  view.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
  view.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
  view.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
  return view
}

func makeVStack(spacing: CGFloat = 0) -> NSStackView {
  let stack = NSStackView()
  stack.orientation = .vertical
  stack.alignment = .leading
  stack.spacing = spacing
  stack.translatesAutoresizingMaskIntoConstraints = false
  return stack
}

func makeHStack(spacing: CGFloat = 0, alignment: NSLayoutConstraint.Attribute = .centerY)
  -> NSStackView
{
  let stack = NSStackView()
  stack.orientation = .horizontal
  stack.alignment = alignment
  stack.spacing = spacing
  stack.translatesAutoresizingMaskIntoConstraints = false
  return stack
}

/// Adds a child to a vertical stack and makes it span the full content width.
@discardableResult
func addFill(_ view: NSView, to stack: NSStackView, spacingAfter: CGFloat? = nil) -> NSView {
  stack.addArrangedSubview(view)
  if let spacingAfter { stack.setCustomSpacing(spacingAfter, after: view) }
  view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
  return view
}

@discardableResult
func addRow(_ view: NSView, to stack: NSStackView, spacingAfter: CGFloat? = nil) -> NSView {
  stack.addArrangedSubview(view)
  if let spacingAfter { stack.setCustomSpacing(spacingAfter, after: view) }
  return view
}

func pinEdges(_ child: NSView, to parent: NSView, insets: NSEdgeInsets = NSEdgeInsets()) {
  child.translatesAutoresizingMaskIntoConstraints = false
  NSLayoutConstraint.activate([
    child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: insets.left),
    child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -insets.right),
    child.topAnchor.constraint(equalTo: parent.topAnchor, constant: insets.top),
    child.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -insets.bottom),
  ])
}

extension NSView {
  /// Resolve dynamic NSColor values against the current appearance before writing them
  /// into layer-backed properties (CALayer colors don't re-resolve on appearance change).
  func performWithResolvedColors(_ body: () -> Void) {
    effectiveAppearance.performAsCurrentDrawingAppearance(body)
  }

  /// Applies dynamic colours to layer properties resolved against the current appearance.
  func applyResolvedLayerColors(background: NSColor, border: NSColor? = nil) {
    performWithResolvedColors {
      layer?.backgroundColor = background.cgColor
      if let border { layer?.borderColor = border.cgColor }
    }
  }
}

// MARK: - Appearance-aware views

/// Base view for AppKit views whose rendering depends on the effective appearance.
///
/// `draw(_:)`-based subclasses rely on the inherited display invalidation. Layer-backed
/// subclasses override `applyLayerColors()`, because `CALayer` keeps the `CGColor` that was
/// resolved against the appearance current when it was assigned.
class AppearanceAwareView: NSView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    translatesAutoresizingMaskIntoConstraints = false
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
    applyLayerColors()
  }

  /// Subclasses write their appearance-dependent colours into `layer` here.
  func applyLayerColors() {}
}

// MARK: - Pre-rasterized status bar images

/// Renders a menu-bar item image into a `scale`x `NSBitmapImageRep` once, so the status bar
/// snapshot only blits the bitmap instead of re-running a deferred drawing handler.
///
/// `isTemplate` images are recoloured by the menu bar (light/dark, click highlight); the
/// non-template network image manages its own text colour and bakes coloured activity dots.
func makeStatusImage(
  size: NSSize, isTemplate: Bool, scale: CGFloat, draw: () -> Void
) -> NSImage {
  guard
    let representation = NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: Int(size.width * scale),
      pixelsHigh: Int(size.height * scale),
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0)
  else {
    return NSImage(size: size)
  }
  representation.size = size
  NSGraphicsContext.saveGraphicsState()
  if let context = NSGraphicsContext(bitmapImageRep: representation) {
    NSGraphicsContext.current = context
    draw()
  }
  NSGraphicsContext.restoreGraphicsState()
  let image = NSImage(size: size)
  image.addRepresentation(representation)
  image.isTemplate = isTemplate
  return image
}
