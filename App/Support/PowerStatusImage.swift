import AppKit

/// A compact value and a quieter unit share one baseline. Two-digit values keep
/// the same width. A leading bolt becomes a fan when forced cooling is active.
enum PowerStatusImage {
  static func make(value: String, forced: Bool) -> NSImage {
    let valueWidth = ceil(label(value.count > 2 ? "99+" : "88").size().width)
    let iconWidth = forced ? 12.0 : 9.0
    let offset = iconWidth + 2
    let image = NSImage(
      size: NSSize(width: valueWidth + offset, height: 22), flipped: false
    ) { _ in
      let text = label(value)
      let size = text.size()
      text.draw(at: NSPoint(x: offset + valueWidth - size.width, y: floor((22 - size.height) / 2)))
      if let symbol = NSImage(
        systemSymbolName: forced ? "fan.fill" : "bolt.fill", accessibilityDescription: nil)
      {
        let scale = min(iconWidth / symbol.size.width, 13 / symbol.size.height)
        let size = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
        symbol.draw(
          in: NSRect(
            x: (iconWidth - size.width) / 2, y: (22 - size.height) / 2,
            width: size.width, height: size.height))
      }
      return true
    }
    image.isTemplate = true
    return image
  }

  private static func label(_ value: String) -> NSAttributedString {
    let text = NSMutableAttributedString(
      string: value,
      attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
        .foregroundColor: NSColor.black,
      ])
    text.addAttribute(.kern, value: 0.5, range: NSRange(location: text.length - 1, length: 1))
    text.append(
      NSAttributedString(
        string: "W",
        attributes: [
          .font: NSFont.systemFont(ofSize: 10, weight: .regular),
          .foregroundColor: NSColor.black,
        ]))
    return text
  }
}
