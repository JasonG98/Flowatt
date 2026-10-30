import AppKit

/// Keep the numbers templated so macOS supplies the correct menu-bar text color.
/// Colored activity dots are drawn separately by NetworkActivityView.
enum NetworkStatusImage {
  static func make(download: String, upload: String) -> NSImage {
    let image = NSImage(size: NSSize(width: 62, height: 22), flipped: false) { bounds in
      let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium),
        .foregroundColor: NSColor.black,
      ]
      for (value, y) in [(download, 11.0), (upload, 0.0)] {
        let text = value as NSString
        let width = text.size(withAttributes: attributes).width
        text.draw(at: NSPoint(x: bounds.width - width, y: y), withAttributes: attributes)
      }
      return true
    }
    image.isTemplate = true
    return image
  }
}
