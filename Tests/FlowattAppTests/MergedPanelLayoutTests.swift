import AppKit
import Testing

@testable import Flowatt

@Test @MainActor func mergedPanelBuildsAllBlocksAtTheWideLayout() {
  let model = AppModel()
  let controller = MergedPanelViewController(
    model: model, actions: PanelActions(settings: {}, quit: {}))
  let content = controller.buildContent()
  content.layoutSubtreeIfNeeded()

  #expect(!descendants(of: AppUsageRowsView.self, in: content).isEmpty)
  #expect(!descendants(of: BatteryRingView.self, in: content).isEmpty)
  #expect(!descendants(of: HistoryChartView.self, in: content).isEmpty)

  let size = content.fittingSize
  #expect(size.width >= 500)
  #expect(size.height > 550)
  #expect(size.height < 850)
}

@Test @MainActor func statusBadgeReresolvesItsDotAndBackgroundOnAppearanceChange() throws {
  let badge = StatusBadgeView()
  badge.appearance = NSAppearance(named: .aqua)
  badge.update(text: "已连接", color: PanelPalette.stateOK)
  let row = try #require(descendants(of: NSStackView.self, in: badge).first)
  let dot = try #require(row.arrangedSubviews.first?.layer)
  let lightDot = try #require(dot.backgroundColor)
  let lightBackground = try #require(badge.layer?.backgroundColor)

  badge.appearance = NSAppearance(named: .darkAqua)
  badge.viewDidChangeEffectiveAppearance()
  badge.performWithResolvedColors {
    #expect(dot.backgroundColor == PanelPalette.stateOK.cgColor)
    #expect(badge.layer?.backgroundColor == NSColor.labelColor.withAlphaComponent(0.06).cgColor)
  }
  #expect(dot.backgroundColor != lightDot)
  #expect(badge.layer?.backgroundColor != lightBackground)
}

@Test @MainActor func panelBackdropKeepsContentInsetWithoutShrinkingTheGlassHost() throws {
  for style: PanelBackdropStyle in [.glass, .opaque] {
    let root = PanelRootView(backdropStyle: style)
    let content = NSView()
    let height = content.heightAnchor.constraint(equalToConstant: 120)
    height.isActive = true
    root.installContent(content)
    // Exercise both first layout and the resize used when fan details become available.
    for contentHeight: CGFloat in [120, 240] {
      height.constant = contentHeight
      root.setFrameSize(root.fittingSize)
      root.layoutSubtreeIfNeeded()
      #expect(root.bounds.size == NSSize(width: 560, height: contentHeight + 36))
      #expect(content.convert(content.bounds, to: root) == root.bounds.insetBy(dx: 18, dy: 18))
      if style == .glass {
        let glass = try #require(root.subviews.first as? NSGlassEffectView)
        let host = try #require(glass.contentView)
        #expect(host.convert(host.bounds, to: root) == root.bounds)
      }
    }
  }
}

@Test @MainActor func panelRootClipsCompositedLayersAtEveryCornerAfterResize() throws {
  for style: PanelBackdropStyle in [.glass, .opaque] {
    let root = PanelRootView(backdropStyle: style)
    let content = NSView()
    let height = content.heightAnchor.constraint(equalToConstant: 120)
    height.isActive = true
    root.installContent(content)
    let layer = try #require(root.layer)
    // A solid composited surface must not leak through the corners even when the glass
    // itself is already rounded. Checking the glass's screenshot alone misses this boundary.
    let surface = CALayer()
    surface.backgroundColor = NSColor.black.cgColor
    layer.addSublayer(surface)
    for contentHeight: CGFloat in [120, 240] {
      height.constant = contentHeight
      root.setFrameSize(root.fittingSize)
      root.layoutSubtreeIfNeeded()
      surface.frame = root.bounds
      let width = Int(root.bounds.width)
      let height = Int(root.bounds.height)
      var pixels = [UInt8](repeating: 0, count: width * height * 4)
      try pixels.withUnsafeMutableBytes { bytes in
        let context = try #require(
          CGContext(
            data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              | CGBitmapInfo.byteOrder32Big.rawValue))
        layer.render(in: context)
      }
      for (x, y) in [(1, 1), (width - 2, 1), (1, height - 2), (width - 2, height - 2)] {
        #expect(pixels[(y * width + x) * 4 + 3] == 0, "Outer surface must have transparent corners")
      }
      #expect(pixels[((height / 2) * width + width / 2) * 4 + 3] == 255)
    }
  }
}

@Test @MainActor func mergedPanelFooterStaysAtTheTrailingEdgeAndReceivesClicks() throws {
  let model = AppModel()
  var settingsClicks = 0
  var quitClicks = 0
  let controller = MergedPanelViewController(
    model: model,
    actions: PanelActions(settings: { settingsClicks += 1 }, quit: { quitClicks += 1 }))
  let root = controller.view
  controller.panelRefresh()
  root.setFrameSize(root.fittingSize)
  root.layoutSubtreeIfNeeded()
  let buttons = footerButtons(in: root)
  #expect(buttons.map(\.title) == ["设置", "退出"])
  let settings = try #require(buttons.first)
  let quit = try #require(buttons.last)
  let settingsFrame = settings.convert(settings.bounds, to: root)
  let quitFrame = quit.convert(quit.bounds, to: root)
  #expect(settingsFrame.minX > root.bounds.midX)
  #expect(abs(quitFrame.maxX - (root.bounds.maxX - 18)) < 1)
  #expect(abs(quitFrame.minX - settingsFrame.maxX - 4) < 1)
  for button in buttons {
    let center = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: root)
    #expect(root.hitTest(center) === button)
    button.performClick(nil)
  }
  #expect(settingsClicks == 1)
  #expect(quitClicks == 1)
}

@MainActor
private func footerButtons(in view: NSView) -> [QuietButton] {
  if let button = view as? QuietButton { return [button] }
  return view.subviews.flatMap { footerButtons(in: $0) }
}
