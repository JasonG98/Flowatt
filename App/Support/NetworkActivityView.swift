import AppKit

/// A noninteractive overlay preserves native status-button highlighting and dragging
/// while allowing the activity dots to retain their own colors.
final class NetworkActivityView: NSView {
  private(set) var downloadActive = false
  private(set) var uploadActive = false

  func update(download: Double, upload: Double, available: Bool) {
    let down = available && download.isFinite && download > 0
    let up = available && upload.isFinite && upload > 0
    guard down != downloadActive || up != uploadActive else { return }
    downloadActive = down
    uploadActive = up
    needsDisplay = true
  }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let button = superview as? NSStatusBarButton, let cell = button.cell else { return }
    let imageFrame = convert(cell.imageRect(forBounds: button.bounds), from: button)
    Self.drawDots(in: imageFrame, downloadActive: downloadActive, uploadActive: uploadActive)
  }

  static func drawDots(in imageFrame: NSRect, downloadActive: Bool, uploadActive: Bool) {
    let dimmed = NSColor.labelColor.withAlphaComponent(0.2)
    for (active, color, y) in [
      (downloadActive, NSColor.systemGreen, 14.5),
      (uploadActive, NSColor.systemRed, 3.5),
    ] {
      (active ? color : dimmed).setFill()
      NSBezierPath(
        ovalIn: NSRect(x: imageFrame.minX + 2, y: imageFrame.minY + y, width: 4, height: 4)
      ).fill()
    }
  }
}
