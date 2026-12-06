import AppKit
import Testing

@testable import Flowatt

// MARK: - D 渲染离屏测试
//
// 合并菜单栏项：非模板、预栅格化、双行网速圆点烘焙在左，功率区为单色。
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
}

@MainActor
private func isActiveTeal(_ color: NSColor) -> Bool {
  color.alphaComponent > 0.8 && color.greenComponent > 0.35 && color.blueComponent > 0.3
    && color.redComponent < 0.2
}

@MainActor
private func isActiveGraphite(_ color: NSColor) -> Bool {
  guard color.alphaComponent > 0.8 else { return false }
  let red = color.redComponent
  let green = color.greenComponent
  let blue = color.blueComponent
  return red > 0.3 && red < 0.6 && abs(red - green) < 0.1 && abs(green - blue) < 0.1
}

private func content(
  mode: MenuBarContent = .all, downloadActive: Bool = true, uploadActive: Bool = true,
  isDark: Bool = false
) -> MergedStatusImage.Content {
  MergedStatusImage.Content(
    display: MergedMenuBarPresentation.Display(
      download: "1.20 MB/s", upload: "34.0 KB/s", powerValue: "17",
      downloadActive: downloadActive, uploadActive: uploadActive, forced: false, mode: mode),
    isDark: isDark,
    increasedContrast: false)
}

@Test @MainActor func mergedImageIsPrerasterizedNonTemplateAtFixedWidths() throws {
  let all = try RasterizedImage(MergedStatusImage.make(content(mode: .all)))
  #expect(all.image.size == NSSize(width: 118, height: 22))
  #expect(all.image.isTemplate == false, "圆点必须保留彩色，合并图不能是模板图")
  #expect(all.representation.pixelsWide == 236)
  #expect(all.representation.pixelsHigh == 44)

  let network = try RasterizedImage(MergedStatusImage.make(content(mode: .network)))
  #expect(network.image.size == NSSize(width: 70, height: 22))
  let power = try RasterizedImage(MergedStatusImage.make(content(mode: .power)))
  #expect(power.image.size == NSSize(width: 54, height: 22))
  #expect(MergedStatusImage.length(for: .all) == 118)
  #expect(MergedStatusImage.length(for: .network) == 70)
  #expect(MergedStatusImage.length(for: .power) == 54)
}

@Test @MainActor func activeDotsAreBakedWithNetworkAndSecondaryColours() throws {
  let raster = try RasterizedImage(
    MergedStatusImage.make(content(downloadActive: true, uploadActive: true, isDark: false)))
  let download = try #require(
    raster.color(MergedStatusImage.dotX + 1, MergedStatusImage.downloadDotY))
  let upload = try #require(
    raster.color(MergedStatusImage.dotX + 1, MergedStatusImage.uploadDotY))
  #expect(isActiveTeal(download), "下载圆点应为网络强调色")
  #expect(isActiveGraphite(upload), "上传圆点应为次级石墨色")
}

@Test @MainActor func inactiveDotsAreDimmedAndContrastCanRaiseThem() throws {
  let dimmed = try #require(
    RasterizedImage(MergedStatusImage.make(content(downloadActive: false, uploadActive: false)))
      .color(MergedStatusImage.dotX + 1, MergedStatusImage.downloadDotY))
  #expect(dimmed.alphaComponent > 0.05 && dimmed.alphaComponent < 0.35)

  let contrastContent = MergedStatusImage.Content(
    display: MergedMenuBarPresentation.Display(
      download: "0 B/s", upload: "0 B/s", powerValue: "10", downloadActive: false,
      uploadActive: false, forced: false, mode: .all),
    isDark: true, increasedContrast: true)
  let contrasted = try #require(
    RasterizedImage(MergedStatusImage.make(contrastContent))
      .color(MergedStatusImage.dotX + 1, MergedStatusImage.downloadDotY))
  #expect(contrasted.alphaComponent > dimmed.alphaComponent)
}

@Test @MainActor func menuBarTextColourFollowsAppearance() throws {
  for isDark in [false, true] {
    let raster = try RasterizedImage(MergedStatusImage.make(content(isDark: isDark)))
    let bitmap = raster.representation
    let scale = MergedStatusImage.rasterScale
    let start = Int((MergedStatusImage.dotX + MergedStatusImage.dotDiameter + 1) * scale)
    let end = Int((MergedStatusImage.dividerX - 1) * scale)
    for row in [0..<(bitmap.pixelsHigh / 2), (bitmap.pixelsHigh / 2)..<bitmap.pixelsHigh] {
      var brightness: [CGFloat] = []
      for y in row {
        for x in start..<end {
          if let pixel = bitmap.colorAt(x: x, y: y), pixel.alphaComponent > 0.5 {
            brightness.append(pixel.brightnessComponent)
          }
        }
      }
      #expect(!brightness.isEmpty)
      #expect(brightness.allSatisfy { isDark ? $0 > 0.8 : $0 < 0.2 })
    }
  }
}

@Test @MainActor func enlargedPowerReadingsLeaveSpaceAfterTheIcon() throws {
  for mode: MenuBarContent in [.all, .power] {
    for value in ["0", "17", "99", "99+", "—"] {
      for forced in [false, true] {
        var sample = content(mode: mode)
        sample.display.powerValue = value
        sample.display.forced = forced
        let raster = try RasterizedImage(MergedStatusImage.make(sample))
        // Even the widest label must leave a clear column between the icon and the number.
        let gapX: CGFloat = mode == .all ? 78 : 13
        for y: CGFloat in stride(from: 2, through: 20, by: 0.5) {
          let pixel = try #require(raster.color(gapX, y))
          #expect(pixel.alphaComponent < 0.05, "\(mode) \(value) overlaps the power icon")
        }
      }
    }
  }
}
