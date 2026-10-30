import AppKit
import Testing

@testable import Flowatt

// MARK: - D 渲染离屏测试
//
// 网络图：非模板、预栅格化、圆点烘焙；功率图：模板、预栅格化、符号/属性缓存。
// 全部通过读取 NSBitmapImageRep 像素验证，不依赖真实菜单栏或截图权限。

private struct RasterizedImage {
  let image: NSImage
  let representation: NSBitmapImageRep

  @MainActor
  init(_ image: NSImage) throws {
    self.image = image
    self.representation = try #require(
      image.representations.compactMap { $0 as? NSBitmapImageRep }.first,
      "应为预栅格化 NSBitmapImageRep，而不是 deferred drawingHandler")
  }

  /// 位图行 0 在顶部；把 AppKit 点坐标（原点左下）转换成像素坐标。
  func point(_ x: CGFloat, _ y: CGFloat) -> (px: Int, py: Int) {
    let scaleX = CGFloat(representation.pixelsWide) / representation.size.width
    let scaleY = CGFloat(representation.pixelsHigh) / representation.size.height
    return (
      Int((x * scaleX).rounded(.down)),
      Int(((representation.size.height - y) * scaleY).rounded(.down)) - 1
    )
  }

  func color(_ x: CGFloat, _ y: CGFloat) -> NSColor? {
    let point = point(x, y)
    guard point.px >= 0, point.py >= 0 else { return nil }
    return representation.colorAt(x: point.px, y: point.py)
  }

  func allPixels() -> [(x: Int, y: Int, color: NSColor)] {
    var pixels: [(x: Int, y: Int, color: NSColor)] = []
    for y in 0..<representation.pixelsHigh {
      for x in 0..<representation.pixelsWide {
        if let color = representation.colorAt(x: x, y: y) {
          pixels.append((x, y, color))
        }
      }
    }
    return pixels
  }

  /// 点坐标矩形（左下原点）→ 位图顶部原点行区间。
  func rows(_ y: CGFloat, height: CGFloat) -> ClosedRange<Int> {
    let scaleY = CGFloat(representation.pixelsHigh) / representation.size.height
    let top = Int(((representation.size.height - y - height) * scaleY).rounded(.down))
    let bottom = Int(((representation.size.height - y) * scaleY).rounded(.down)) - 1
    return top...bottom
  }
}

@MainActor
private func isActiveGreen(_ color: NSColor) -> Bool {
  color.alphaComponent > 0.8 && color.greenComponent > 0.6 && color.redComponent < 0.4
    && color.blueComponent < 0.5
}

@MainActor
private func isActiveRed(_ color: NSColor) -> Bool {
  color.alphaComponent > 0.8 && color.redComponent > 0.7 && color.greenComponent < 0.4
    && color.blueComponent < 0.4
}

@MainActor
private func isOpaqueWhite(_ color: NSColor) -> Bool {
  color.alphaComponent > 0.8 && color.redComponent > 0.8 && color.greenComponent > 0.8
    && color.blueComponent > 0.8
}

@MainActor
private func isOpaqueBlack(_ color: NSColor) -> Bool {
  color.alphaComponent > 0.8 && color.redComponent < 0.2 && color.greenComponent < 0.2
    && color.blueComponent < 0.2
}

// MARK: - 网络图：D 渲染契约

@Test @MainActor func networkImageIsPrerasterizedNonTemplateWithContractSize() throws {
  let raster = try RasterizedImage(
    NetworkStatusImage.make(
      .init(download: "1.2 MB/s", upload: "34.5 KB/s", downloadActive: true, uploadActive: true)))
  #expect(raster.image.size == NSSize(width: 62, height: 22))
  #expect(raster.image.isTemplate == false, "圆点必须保留彩色，网络图不能是模板图")
  #expect(raster.representation.size == raster.image.size)
  #expect(raster.representation.pixelsWide == Int(62 * NetworkStatusImage.rasterScale))
  #expect(raster.representation.pixelsHigh == Int(22 * NetworkStatusImage.rasterScale))
  #expect(NetworkMenuBarPresentation.length == 70)
}

@Test @MainActor func networkActivityDotsAreBakedAtContractPositions() throws {
  let raster = try RasterizedImage(
    NetworkStatusImage.make(
      .init(download: "1.2 MB/s", upload: "34.5 KB/s", downloadActive: true, uploadActive: true)))
  let greenPixels = raster.allPixels().filter { isActiveGreen($0.color) }
  let redPixels = raster.allPixels().filter { isActiveRed($0.color) }
  #expect(greenPixels.count > 20, "下载圆点应烘焙为 systemGreen")
  #expect(redPixels.count > 20, "上传圆点应烘焙为 systemRed")

  let downloadRows = raster.rows(
    NetworkStatusImage.downloadDotY, height: NetworkStatusImage.dotDiameter)
  let uploadRows = raster.rows(
    NetworkStatusImage.uploadDotY, height: NetworkStatusImage.dotDiameter)
  let dotColumns =
    raster.point(NetworkStatusImage.dotX, 0)
    .px...(raster.point(NetworkStatusImage.dotX, 0).px
    + Int(NetworkStatusImage.dotDiameter * NetworkStatusImage.rasterScale))
  #expect(greenPixels.allSatisfy { downloadRows.contains($0.y) && dotColumns.contains($0.x) })
  #expect(redPixels.allSatisfy { uploadRows.contains($0.y) && dotColumns.contains($0.x) })
  // 下载点在显示上位于上传点上方（位图行号更小）。
  let greenCenter = greenPixels.map(\.y).reduce(0, +) / greenPixels.count
  let redCenter = redPixels.map(\.y).reduce(0, +) / redPixels.count
  #expect(greenCenter < redCenter)
}

@Test @MainActor func networkInactiveDotsAreDimmedAndContrastCanRaiseThem() throws {
  let inactive = try RasterizedImage(
    NetworkStatusImage.make(
      .init(
        download: "0 B/s", upload: "0 B/s", downloadActive: false, uploadActive: false, isDark: true
      )))
  let activeColors = inactive.allPixels().filter {
    isActiveGreen($0.color) || isActiveRed($0.color)
  }
  #expect(activeColors.isEmpty, "无流量时圆点不能饱和点亮")

  let dotPoint = (x: NetworkStatusImage.dotX + 1, y: NetworkStatusImage.downloadDotY + 1)
  let dimmed = try #require(
    inactive.color(NetworkStatusImage.dotX + 1, NetworkStatusImage.downloadDotY + 1))
  #expect(dimmed.alphaComponent > 0.05 && dimmed.alphaComponent < 0.35)

  let contrasted = try RasterizedImage(
    NetworkStatusImage.make(
      .init(
        download: "0 B/s", upload: "0 B/s", downloadActive: false, uploadActive: false,
        isDark: true,
        increasedContrast: true)))
  let boosted = try #require(contrasted.color(dotPoint.x, dotPoint.y))
  #expect(boosted.alphaComponent > dimmed.alphaComponent + 0.05, "增强对比度应提升暗圆点可见度")
}

@Test @MainActor func networkTextColorFollowsMenuBarAppearance() throws {
  let dark = try RasterizedImage(
    NetworkStatusImage.make(
      .init(
        download: "1.2 MB/s", upload: "34.5 KB/s", downloadActive: true, uploadActive: true,
        isDark: true)))
  let light = try RasterizedImage(
    NetworkStatusImage.make(
      .init(
        download: "1.2 MB/s", upload: "34.5 KB/s", downloadActive: true, uploadActive: true,
        isDark: false)))
  // 文本在右半区（圆点在左侧 2–6pt）。
  let textRegion = { (raster: RasterizedImage) in
    raster.allPixels().filter { $0.x > raster.point(10, 0).px }
  }
  let darkWhite = textRegion(dark).filter { isOpaqueWhite($0.color) }.count
  let darkBlack = textRegion(dark).filter { isOpaqueBlack($0.color) }.count
  let lightWhite = textRegion(light).filter { isOpaqueWhite($0.color) }.count
  let lightBlack = textRegion(light).filter { isOpaqueBlack($0.color) }.count
  #expect(darkWhite > darkBlack, "深色菜单栏文字应为白色（自管理颜色）")
  #expect(lightBlack > lightWhite, "浅色菜单栏文字应为黑色（自管理颜色）")
  #expect(dark.representation.tiffRepresentation != light.representation.tiffRepresentation)
}

@Test @MainActor func networkContentGateIncludesActivityAppearanceAndContrast() {
  let base = NetworkStatusImage.Content(
    download: "1.2 MB/s", upload: "34.5 KB/s", downloadActive: true, uploadActive: false,
    isDark: true, increasedContrast: false)
  #expect(base == base)
  #expect(
    base
      != NetworkStatusImage.Content(
        download: "1.2 MB/s", upload: "34.5 KB/s", downloadActive: false, uploadActive: false,
        isDark: true))
  #expect(
    base
      != NetworkStatusImage.Content(
        download: "1.2 MB/s", upload: "34.5 KB/s", downloadActive: true, uploadActive: false,
        isDark: false))
  #expect(
    base
      != NetworkStatusImage.Content(
        download: "1.2 MB/s", upload: "34.5 KB/s", downloadActive: true, uploadActive: false,
        isDark: true, increasedContrast: true))

  var gate = PresentationGate<NetworkStatusImage.Content>()
  let firstWrite = gate.shouldWrite(base)
  #expect(firstWrite, "首帧必须写入")
  let repeatedWrite = gate.shouldWrite(base)
  #expect(!repeatedWrite, "相同内容不重复换图")
  var appearanceChanged = base
  appearanceChanged.isDark = false
  let appearanceWrite = gate.shouldWrite(appearanceChanged)
  #expect(appearanceWrite, "外观切换必须重建位图")
  var activityChanged = appearanceChanged
  activityChanged.downloadActive = false
  let activityWrite = gate.shouldWrite(activityChanged)
  #expect(activityWrite, "圆点状态变化必须重建位图")
}

@Test @MainActor func networkAppearanceDetectionMatchesMenuBarAqua() {
  #expect(NetworkStatusImage.isDark(NSAppearance(named: .darkAqua)!))
  #expect(!NetworkStatusImage.isDark(NSAppearance(named: .aqua)!))
}

@Test @MainActor func networkActivityUsesRawRatesAndErrorState() {
  let tiny = NetworkStatusImage.activity(download: 1, upload: 0, available: true)
  #expect(tiny.download)
  #expect(!tiny.upload)
  let unavailable = NetworkStatusImage.activity(download: 1, upload: 2, available: false)
  #expect(!unavailable.download)
  #expect(!unavailable.upload)
  let invalid = NetworkStatusImage.activity(download: .infinity, upload: .nan, available: true)
  #expect(!invalid.download)
  #expect(!invalid.upload)
}

// MARK: - 功率图：模板契约与缓存

@Test @MainActor func powerImageIsPrerasterizedTemplateWithWidthContract() throws {
  let normal = try RasterizedImage(PowerStatusImage.make(value: "16", forced: false))
  #expect(normal.image.size == NSSize(width: 37, height: 22))
  #expect(normal.image.size.width + 2 == 39, "普通功率项宽度契约 39pt")
  #expect(normal.image.isTemplate, "功率图必须保持模板着色")
  #expect(normal.representation.pixelsWide == Int(37 * PowerStatusImage.rasterScale))

  let forced = try RasterizedImage(PowerStatusImage.make(value: "16", forced: true))
  #expect(forced.image.size.width + 2 == 42, "风扇图标宽度契约 42pt")
  #expect(
    try RasterizedImage(PowerStatusImage.make(value: "99+", forced: false)).image.size.width + 2
      == 46)
  // 一位数与两位数同宽，避免 item 宽度抖动。
  #expect(PowerStatusImage.make(value: "7", forced: false).size == normal.image.size)
}

@Test @MainActor func powerImageDrawsIconAndTextIntoTheBitmap() throws {
  let raster = try RasterizedImage(PowerStatusImage.make(value: "16", forced: false))
  let iconColumns = 0...raster.point(10, 0).px
  let textColumns = raster.point(12, 0).px...raster.representation.pixelsWide - 1
  let iconPixels = raster.allPixels().filter {
    iconColumns.contains($0.x) && $0.color.alphaComponent > 0.5
  }
  let textPixels = raster.allPixels().filter {
    textColumns.contains($0.x) && $0.color.alphaComponent > 0.5
  }
  #expect(iconPixels.count > 10, "闪电图标应绘制在左侧图标区")
  #expect(textPixels.count > 10, "数值/单位应绘制在图标右侧")
}

@Test @MainActor func powerSymbolsAndWidthsAreCached() {
  #expect(PowerStatusImage.boltSymbol != nil)
  #expect(PowerStatusImage.fanSymbol != nil)
  #expect(PowerStatusImage.boltSymbol === PowerStatusImage.boltSymbol, "bolt symbol 必须缓存复用")
  #expect(PowerStatusImage.fanSymbol === PowerStatusImage.fanSymbol, "fan symbol 必须缓存复用")
  #expect(PowerStatusImage.valueWidth(for: "16") == PowerStatusImage.valueWidth(for: "7"))
  #expect(PowerStatusImage.valueWidth(for: "99+") > PowerStatusImage.valueWidth(for: "88"))
}

@Test @MainActor func powerPresentationImageStillDrivesItemLength() {
  func length(value: String, forced: Bool) -> CGFloat {
    let display = PowerMenuBarPresentation.Display(value: value, forced: forced)
    return PowerMenuBarPresentation.length(forImage: PowerMenuBarPresentation.image(for: display))
  }
  #expect(length(value: "16", forced: false) == 39)
  #expect(length(value: "16", forced: true) == 42)
  #expect(length(value: "99+", forced: false) == 46)
}
