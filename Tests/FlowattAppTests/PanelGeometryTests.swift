import AppKit
import FlowattCore
import Foundation
import Testing

@testable import Flowatt

private let referenceNow = Date(timeIntervalSinceReferenceDate: 800_000_000)

private func point(
  secondsAgo: Double, first: Double, second: Double = 0, now: Date = referenceNow
) -> HistoryPoint {
  HistoryPoint(
    date: now.addingTimeInterval(-secondsAgo), first: first, second: second)
}

@Test @MainActor func chartPeakOnlyCountsPointsInsideTheWindow() {
  let points = [
    point(secondsAgo: 90, first: 9_999),
    point(secondsAgo: 20, first: 400, second: 900),
    point(secondsAgo: 1, first: 300, second: 200),
  ]
  let network = PanelChartGeometry.peak(
    points: points, seconds: 60, showsSecondSeries: true, power: false, now: referenceNow)
  #expect(network.peak == 900)
  let power = PanelChartGeometry.peak(
    points: points, seconds: 60, showsSecondSeries: false, power: true, now: referenceNow)
  #expect(power.peak == 400)
}

@Test @MainActor func chartDistinguishesMissingAndMeasuredZeroPeaks() {
  for power in [false, true] {
    let chart = HistoryChartView(power: power)
    #expect(chart.accessibilityValue() as? String == "峰值 —")
    let zero = point(secondsAgo: 60, first: 0)
    chart.update(
      points: [zero], seconds: 60, showsSecondSeries: !power, bits: false, now: referenceNow)
    #expect(chart.accessibilityValue() as? String == (power ? "峰值 0.0 W" : "峰值 0 B/s"))
    chart.update(
      points: [zero], seconds: 60, showsSecondSeries: !power, bits: false,
      now: referenceNow.addingTimeInterval(1))
    #expect(chart.accessibilityValue() as? String == "峰值 —")
  }
}

@Test @MainActor func chartScaleHasAReadableFloor() {
  let points = [point(secondsAgo: 5, first: 3, second: 1)]
  let network = PanelChartGeometry.peak(
    points: points, seconds: 60, showsSecondSeries: true, power: false, now: referenceNow)
  #expect(network.scale == 100)
  let nearlyIdle = [point(secondsAgo: 5, first: 0.2)]
  let power = PanelChartGeometry.peak(
    points: nearlyIdle, seconds: 60, showsSecondSeries: false, power: true, now: referenceNow)
  #expect(power.scale == 1)
}

@Test @MainActor func chartCoordinatesAnchorNewestPointToTheRightEdge() {
  let points = [
    point(secondsAgo: 60, first: 0),
    point(secondsAgo: 30, first: 50),
    point(secondsAgo: 0, first: 100),
  ]
  let coordinates = PanelChartGeometry.coordinates(
    points: points, seconds: 60, series: 0, size: CGSize(width: 300, height: 100),
    scale: 100, now: referenceNow)
  #expect(coordinates.count == 3)
  #expect(abs(coordinates[0].x - 0) < 0.001)
  #expect(abs(coordinates[2].x - 300) < 0.001)
  #expect(coordinates.map(\.y) == [2, 49, 96])
}

@Test @MainActor func chartCoordinatesClampOutOfRangeValues() {
  let points = [
    point(secondsAgo: 10, first: -50),
    point(secondsAgo: 0, first: 250),
  ]
  let coordinates = PanelChartGeometry.coordinates(
    points: points, seconds: 60, series: 0, size: CGSize(width: 100, height: 50),
    scale: 100, now: referenceNow)
  // Negative values sit on the baseline, positive overflow clamps to the top edge.
  #expect(coordinates.map(\.y) == [2, 46])
}

@Test @MainActor func chartRendersZeroAtTheBottomAndFullScaleAtTheTop() throws {
  let plot = ChartPlotView(frame: NSRect(x: 0, y: 0, width: 100, height: 44))
  #expect(!plot.isFlipped)
  let points = [
    point(secondsAgo: 60, first: 0), point(secondsAgo: 40, first: 0),
    point(secondsAgo: 20, first: 100, second: 100), point(secondsAgo: 0, first: 100, second: 100),
  ]
  for power in [false, true] {
    _ = plot.update(
      points: points, seconds: 60, showsSecondSeries: !power, power: power, now: referenceNow)
    let image = makeStatusImage(size: plot.bounds.size, isTemplate: false, scale: 1) {
      plot.draw(plot.bounds)
    }
    let bitmap = try #require(image.representations.first as? NSBitmapImageRep)
    for (x, high) in [(15, false), (85, true)] {
      // Row zero is the top of the bitmap. Only strokes exceed the fill and baseline alpha.
      let top = (0..<8).contains { (bitmap.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.5 }
      let bottom = (36..<44).contains { (bitmap.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.5 }
      #expect(top == high)
      #expect(bottom == !high)
    }
  }
}

@Test @MainActor func chartCoordinatesOfAnEmptySeriesAreEmpty() {
  #expect(
    PanelChartGeometry.coordinates(
      points: [], seconds: 60, series: 1, size: CGSize(width: 300, height: 100),
      scale: 100, now: referenceNow
    ).isEmpty)
}

@Test @MainActor func batteryRingFractionClampsToUnitRange() {
  #expect(PanelBatteryRing.fraction(percent: nil) == 0)
  #expect(PanelBatteryRing.fraction(percent: -5) == 0)
  #expect(PanelBatteryRing.fraction(percent: 50) == 0.5)
  #expect(PanelBatteryRing.fraction(percent: 150) == 1)
}

@Test @MainActor func fanGaugeFractionHandlesMissingOrZeroMaximum() {
  #expect(FanGauge.fraction(current: 1_200, maximum: 0) == 0)
  #expect(FanGauge.fraction(current: 1_200, maximum: 2_400) == 0.5)
  #expect(FanGauge.fraction(current: 3_000, maximum: 2_400) == 1)
  #expect(FanGauge.fraction(current: -1, maximum: 2_400) == 0)
}

@Test @MainActor func panelBackdropFollowsAccessibilityFallbacks() {
  #expect(
    PanelBackdropStyle.resolve(reduceTransparency: false, increaseContrast: false) == .glass)
  #expect(
    PanelBackdropStyle.resolve(reduceTransparency: true, increaseContrast: false) == .opaque)
  #expect(
    PanelBackdropStyle.resolve(reduceTransparency: false, increaseContrast: true) == .opaque)
}

@Test @MainActor func panelWidthMatchesTheMergedLayout() {
  // 560 = 18 pt padding + 250 + 24 + 250 + 18 pt padding.
  #expect(PanelMetrics.width == 560)
  #expect(AppKitPanelLayout.contentWidth == 524)
  #expect(
    AppKitPanelLayout.columnWidth * 2 + AppKitPanelLayout.columnGap
      == AppKitPanelLayout.contentWidth)
}
