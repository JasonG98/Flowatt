import FlowattCore
import Foundation
import Testing

@testable import Flowatt

// Pure geometry and layout helpers backing the AppKit detail panels. Keeping these functions
// free of AppKit makes the chart mapping, gauge fractions and glass fallback reviewable in
// unit tests instead of relying on visual inspection only.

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
  #expect(abs(network.peak - 900) < 0.001)
  let power = PanelChartGeometry.peak(
    points: points, seconds: 60, showsSecondSeries: false, power: true, now: referenceNow)
  #expect(abs(power.peak - 400) < 0.001)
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
    point(secondsAgo: 60, first: 100),
    point(secondsAgo: 30, first: 50),
    point(secondsAgo: 0, first: 100),
  ]
  let coordinates = PanelChartGeometry.coordinates(
    points: points, seconds: 60, series: 0, size: CGSize(width: 300, height: 100),
    scale: 100, now: referenceNow)
  #expect(coordinates.count == 3)
  #expect(abs(coordinates[0].x - 0) < 0.001)
  #expect(abs(coordinates[2].x - 300) < 0.001)
  // y = height - 2 - fraction * (height - 6): full scale sits 4 pt from the top.
  #expect(abs(coordinates[2].y - 4) < 0.001)
  // 50 % of the scale sits at half of the 94 pt drawing range above the 2 pt baseline.
  #expect(abs(coordinates[1].y - 51) < 0.001)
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
  #expect(abs(coordinates[0].y - 48) < 0.001)
  #expect(abs(coordinates[1].y - 4) < 0.001)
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

@Test @MainActor func panelWidthMatchesTheSwiftUIBaseline() {
  // The AppKit panels must stay the same 380 pt wide column as the previous SwiftUI panels;
  // height parity is validated by the offscreen measurements in the migration report.
  #expect(PanelMetrics.width == 380)
  #expect(AppKitPanelLayout.contentWidth == PanelMetrics.width - AppKitPanelLayout.padding * 2)
}
