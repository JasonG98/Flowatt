import AppKit

/// D 渲染：网络状态项的预栅格化图像。
///
/// 旧实现用 `NSImage(size:flipped:drawingHandler:)` 画双行文本，并在
/// `NetworkActivityView` 子视图里单独画彩色圆点；每次菜单栏 replicant 快照都会
/// 重新执行 drawingHandler 并重新合成子视图层。
///
/// 现在内容变化时一次性把双行文本 + 圆点画进 `NSBitmapImageRep`（2x 预栅格化），
/// 状态栏快照只做位图 blit。圆点必须保留真实颜色，因此图像**不再模板化**：
/// 文字颜色按菜单栏有效外观自管理（深色→白、浅色→黑），外观变化时重建。
enum NetworkStatusImage {
  /// 图像点尺寸契约：菜单栏 item 长度 70pt，62×22 图像居中。
  static let size = NSSize(width: 62, height: 22)
  /// 位图按 2x 预栅格化：retina 菜单栏 1:1 blit，1x 屏由 AppKit 缩放。
  static let rasterScale: CGFloat = 2
  /// 圆点几何（点坐标，AppKit 原点在左下）。
  static let dotDiameter: CGFloat = 4
  static let dotX: CGFloat = 2
  static let downloadDotY: CGFloat = 14.5
  static let uploadDotY: CGFloat = 3.5
  static let textFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
  /// 圆点未激活时的文字色透明度；增强对比度开启时提高可见度。
  static let dimmedAlpha: CGFloat = 0.2
  static let increasedContrastDimmedAlpha: CGFloat = 0.35

  /// 一次渲染所需的全部输入。`Equatable` 供呈现值门控使用：文本、圆点、
  /// 外观或增强对比度任一变化才重建位图。
  struct Content: Equatable {
    var download: String
    var upload: String
    var downloadActive: Bool = false
    var uploadActive: Bool = false
    var isDark: Bool = false
    var increasedContrast: Bool = false
  }

  static func isDark(_ appearance: NSAppearance) -> Bool {
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
  }

  /// 圆点是否点亮：与四舍五入后的显示文本无关，用原始速率判断，
  /// 使微小流量也能点亮圆点（保持旧 NetworkActivityView 语义）。
  static func activity(
    download: Double, upload: Double, available: Bool
  ) -> (download: Bool, upload: Bool) {
    let downloadActive = available && download.isFinite && download > 0
    let uploadActive = available && upload.isFinite && upload > 0
    return (downloadActive, uploadActive)
  }

  /// 一次性栅格化双行文本与圆点；状态栏快照只 blit 返回的位图。
  static func make(_ content: Content) -> NSImage {
    let textColor: NSColor = content.isDark ? .white : .black
    let dimmedColor = textColor.withAlphaComponent(
      content.increasedContrast ? increasedContrastDimmedAlpha : dimmedAlpha)
    let attributes: [NSAttributedString.Key: Any] = [
      .font: textFont,
      .foregroundColor: textColor,
    ]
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
      for (value, y) in [(content.download, 11.0), (content.upload, 0.0)] {
        let text = value as NSString
        let width = text.size(withAttributes: attributes).width
        text.draw(at: NSPoint(x: size.width - width, y: y), withAttributes: attributes)
      }
      for (active, color, y) in [
        (content.downloadActive, NSColor.systemGreen, downloadDotY),
        (content.uploadActive, NSColor.systemRed, uploadDotY),
      ] {
        (active ? color : dimmedColor).setFill()
        NSBezierPath(
          ovalIn: NSRect(x: dotX, y: y, width: dotDiameter, height: dotDiameter)
        ).fill()
      }
    }
    NSGraphicsContext.restoreGraphicsState()
    let image = NSImage(size: size)
    image.addRepresentation(representation)
    // 非模板：彩色圆点必须保留真实颜色，文字颜色由 Content.isDark 自管理。
    image.isTemplate = false
    return image
  }
}
