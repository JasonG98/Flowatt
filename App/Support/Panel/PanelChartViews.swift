import AppKit
import FlowattCore

// MARK: - History chart (Canvas → NSView.draw)

final class LegendSwatchView: NSView {
  private let dashed: Bool
  private let color: NSColor

  init(color: NSColor, dashed: Bool) {
    self.color = color
    self.dashed = dashed
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: dashed ? 10 : 10),
      heightAnchor.constraint(equalToConstant: 4),
    ])
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func draw(_ dirtyRect: NSRect) {
    color.setFill()
    if dashed {
      NSBezierPath(roundedRect: NSRect(x: 0, y: 1, width: 4, height: 2), xRadius: 1, yRadius: 1)
        .fill()
      NSBezierPath(roundedRect: NSRect(x: 6, y: 1, width: 4, height: 2), xRadius: 1, yRadius: 1)
        .fill()
    } else {
      NSBezierPath(roundedRect: NSRect(x: 0, y: 1, width: 10, height: 2), xRadius: 1, yRadius: 1)
        .fill()
    }
  }
}

// MARK: - Pure chart geometry (unit-testable; drawing lives in ChartPlotView)

enum PanelChartGeometry {
  struct Peak: Equatable {
    let peak: Double
    let scale: Double
  }

  static func recent(points: [HistoryPoint], seconds: Double, now: Date = .now) -> [HistoryPoint] {
    points.filter { $0.date >= now.addingTimeInterval(-seconds) }
  }

  static func peak(
    points: [HistoryPoint], seconds: Double, showsSecondSeries: Bool, power: Bool,
    now: Date = .now
  ) -> Peak {
    let recent = recent(points: points, seconds: seconds, now: now)
    let peak = recent.map { max($0.first, showsSecondSeries ? $0.second : 0) }.max() ?? 0
    return Peak(peak: peak, scale: max(peak, power ? 1 : 100))
  }

  /// Maps one series to view coordinates. `series == 0` is download/primary, `1` is upload.
  static func coordinates(
    points: [HistoryPoint], seconds: Double, series: Int, size: CGSize, scale: Double,
    now: Date = .now
  ) -> [NSPoint] {
    let recent = recent(points: points, seconds: seconds, now: now)
    let end = recent.map(\.date).max() ?? now
    guard size.width > 0, size.height > 0 else { return [] }
    return recent.map { point in
      let xFraction = (point.date.timeIntervalSince(end) + seconds) / seconds
      let x = min(size.width, max(0, xFraction * size.width))
      let raw = series == 0 ? point.first : point.second
      let safeScale = max(scale, .leastNonzeroMagnitude)
      let yFraction = min(1, max(0, raw / safeScale))
      let y = size.height - 2 - yFraction * (size.height - 6)
      return NSPoint(x: x, y: y)
    }
  }
}

final class ChartPlotView: NSView {
  var points: [HistoryPoint] = []
  var seconds: Double = 60
  var showsSecondSeries = false
  var power = false
  var bits = false

  private var scale: Double = 1

  func update(
    points: [HistoryPoint], seconds: Double, showsSecondSeries: Bool, power: Bool,
    bits: Bool
  ) {
    self.points = points
    self.seconds = seconds
    self.showsSecondSeries = showsSecondSeries
    self.power = power
    self.bits = bits
    let snapshot = PanelChartGeometry.peak(
      points: points, seconds: seconds, showsSecondSeries: showsSecondSeries, power: power)
    scale = snapshot.scale
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let bounds = self.bounds
    guard bounds.width > 0, bounds.height > 0 else { return }
    // Grid lines.
    NSColor.secondaryLabelColor.withAlphaComponent(0.16).setStroke()
    let grid = NSBezierPath()
    grid.lineWidth = 0.5
    grid.setLineDash([2, 3], count: 2, phase: 0)
    for fraction in [0.0, 0.5, 1.0] {
      let y = fraction * bounds.height
      grid.move(to: NSPoint(x: 0, y: y))
      grid.line(to: NSPoint(x: bounds.width, y: y))
    }
    grid.stroke()

    let seriesCount = showsSecondSeries ? 2 : 1
    for series in 0..<seriesCount {
      let color = series == 0 ? PanelPalette.download : PanelPalette.upload
      let coordinates = PanelChartGeometry.coordinates(
        points: points, seconds: seconds, series: series, size: bounds.size, scale: scale)
      guard let first = coordinates.first, let last = coordinates.last else { continue }
      let line = NSBezierPath()
      line.lineWidth = 1.6
      line.lineCapStyle = .round
      line.lineJoinStyle = .round
      line.move(to: first)
      for point in coordinates.dropFirst() { line.line(to: point) }

      if series == 0, coordinates.count > 1 {
        let area = line.copy() as! NSBezierPath
        area.line(to: NSPoint(x: last.x, y: 0))
        area.line(to: NSPoint(x: first.x, y: 0))
        area.close()
        if let gradient = NSGradient(colors: [
          color.withAlphaComponent(0.20), color.withAlphaComponent(0.015),
        ]) {
          NSGraphicsContext.saveGraphicsState()
          area.addClip()
          gradient.draw(
            from: NSPoint(x: bounds.midX, y: bounds.maxY - 2),
            to: NSPoint(x: bounds.midX, y: 0), options: [])
          NSGraphicsContext.restoreGraphicsState()
        }
      }
      if series == 1 { line.setLineDash([3, 3], count: 2, phase: 0) }
      color.setStroke()
      line.stroke()
      color.setFill()
      NSBezierPath(
        ovalIn: NSRect(x: last.x - 2, y: last.y - 2, width: 4, height: 4)
      ).fill()
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
}

final class HistoryChartView: NSView {
  private let titleLabel: NSTextField
  private let legendRow = makeHStack(spacing: 10)
  private let peakLabel = makeLabel("", font: PanelPalette.text(9), color: .secondaryLabelColor)
  private let plot = ChartPlotView()
  private let startLabel = makeLabel("", font: PanelPalette.text(9), color: .secondaryLabelColor)
  private let endLabel = makeLabel("现在", font: PanelPalette.text(9), color: .secondaryLabelColor)
  private let power: Bool
  private var points: [HistoryPoint] = []
  private var seconds: Double = 60
  private var showsSecondSeries = false
  private var bits = false

  init(power: Bool) {
    self.power = power
    titleLabel = makeLabel(
      power ? "功率趋势" : "传输趋势", font: PanelPalette.text(10, medium: true))
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    startLabel.stringValue = power ? "5 分钟前" : "60 秒前"

    let header = makeHStack(spacing: 10)
    addRow(titleLabel, to: header)
    addRow(legendRow, to: header)
    addRow(makeSpacer(), to: header)
    addRow(peakLabel, to: header)

    let footer = makeHStack(spacing: 0)
    addRow(startLabel, to: footer)
    addRow(makeSpacer(), to: footer)
    addRow(endLabel, to: footer)

    let stack = makeVStack(spacing: 8)
    addFill(header, to: stack)
    addFill(plot, to: stack)
    addFill(footer, to: stack)
    addSubview(stack)
    pinEdges(stack, to: self)
    NSLayoutConstraint.activate([
      plot.heightAnchor.constraint(equalToConstant: power ? 48 : 56)
    ])
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    update(points: [], seconds: power ? 300 : 60, showsSecondSeries: !power, bits: false)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(points: [HistoryPoint], seconds: Double, showsSecondSeries: Bool, bits: Bool) {
    self.points = points
    self.seconds = seconds
    self.showsSecondSeries = showsSecondSeries
    self.bits = bits
    plot.update(
      points: points, seconds: seconds, showsSecondSeries: showsSecondSeries, power: power,
      bits: bits)

    buildLegendIfNeeded()
    let snapshot = PanelChartGeometry.peak(
      points: points, seconds: seconds, showsSecondSeries: showsSecondSeries, power: power)
    peakLabel.stringValue =
      "峰值 "
      + (power ? DisplayFormat.watts(snapshot.peak) : DisplayFormat.rate(snapshot.peak, bits: bits))
    setAccessibilityLabel(power ? "最近五分钟功率曲线" : "最近六十秒网速曲线，实线为下载，虚线为上传")
    setAccessibilityValue(peakLabel.stringValue)
  }

  private func buildLegendIfNeeded() {
    guard showsSecondSeries, legendRow.arrangedSubviews.isEmpty else {
      if !showsSecondSeries { legendRow.isHidden = true }
      return
    }
    legendRow.isHidden = false
    for (title, color, dashed) in [
      ("下载", PanelPalette.download, false), ("上传", PanelPalette.upload, true),
    ] {
      let item = makeHStack(spacing: 3)
      addRow(LegendSwatchView(color: color, dashed: dashed), to: item)
      addRow(makeLabel(title, font: PanelPalette.caption(9), color: .secondaryLabelColor), to: item)
      addRow(item, to: legendRow)
    }
  }
}
