import AppKit

/// 功率状态项的预栅格化模板图像。
///
/// 模板（`isTemplate = true`）让 macOS 在深色/浅色、点击高亮时自动给内容着色，
/// 因此功率项保持模板渲染。SF Symbol（bolt/fan）、字体、文本属性与两种数值宽度
/// 都是静态缓存，换值只做一次位图栅格化，不再创建 symbol/attributed string 或
/// 保留会在每次快照重跑的 drawingHandler。
enum PowerStatusImage {
  static let height: CGFloat = 22
  /// 位图按 2x 预栅格化：retina 菜单栏 1:1 blit，1x 屏由 AppKit 缩放。
  static let rasterScale: CGFloat = 2
  /// 闪电/风扇图标宽度契约（风扇更宽）。
  static let boltIconWidth: CGFloat = 9
  static let fanIconWidth: CGFloat = 12
  static let iconHeightLimit: CGFloat = 13
  static let iconTextGap: CGFloat = 2

  static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
  static let unitFont = NSFont.systemFont(ofSize: 10, weight: .regular)
  /// 缓存 SF Symbol：整个进程只创建一次，换值时不再重建。
  static let boltSymbol = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)
  static let fanSymbol = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: nil)

  /// 两位数字与 `99+` 的数值区宽度在首次使用时算好并缓存，
  /// 保证 39/42/46 的 item 宽度契约不随每次换值重建而抖动。
  static let plainValueWidth = ceil(attributedLabel("88").size().width)
  static let cappedValueWidth = ceil(attributedLabel("99+").size().width)

  static func valueWidth(for value: String) -> CGFloat {
    value.count > 2 ? cappedValueWidth : plainValueWidth
  }

  static func iconWidth(forced: Bool) -> CGFloat { forced ? fanIconWidth : boltIconWidth }

  /// 一次性栅格化数值、单位与图标；状态栏快照只 blit 返回的模板位图。
  static func make(value: String, forced: Bool) -> NSImage {
    let valueWidth = valueWidth(for: value)
    let iconWidth = iconWidth(forced: forced)
    let offset = iconWidth + iconTextGap
    let size = NSSize(width: valueWidth + offset, height: height)
    guard
      let representation = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size.width * rasterScale),
        pixelsHigh: Int(size.height * rasterScale),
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
      let text = attributedLabel(value)
      let textSize = text.size()
      text.draw(
        at: NSPoint(
          x: offset + valueWidth - textSize.width,
          y: floor((height - textSize.height) / 2)))
      if let symbol = forced ? fanSymbol : boltSymbol {
        let scale = min(iconWidth / symbol.size.width, iconHeightLimit / symbol.size.height)
        let iconSize = NSSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
        symbol.draw(
          in: NSRect(
            x: (iconWidth - iconSize.width) / 2,
            y: (height - iconSize.height) / 2,
            width: iconSize.width,
            height: iconSize.height))
      }
    }
    NSGraphicsContext.restoreGraphicsState()
    let image = NSImage(size: size)
    image.addRepresentation(representation)
    // 模板：菜单栏负责深浅色/高亮着色；位图内容只作为 alpha 掩码。
    image.isTemplate = true
    return image
  }

  /// 数值（12pt 常规）+ 略小单位（10pt）共享基线，末位加 0.5 kern。
  static func attributedLabel(_ value: String) -> NSAttributedString {
    let text = NSMutableAttributedString(
      string: value,
      attributes: [
        .font: valueFont,
        .foregroundColor: NSColor.black,
      ])
    text.addAttribute(.kern, value: 0.5, range: NSRange(location: text.length - 1, length: 1))
    text.append(
      NSAttributedString(
        string: "W",
        attributes: [
          .font: unitFont,
          .foregroundColor: NSColor.black,
        ]))
    return text
  }
}
