import Foundation
import Testing

@testable import FlowattCore

@Test func statusRateKeepsThreeDigitsAcrossRoundingBoundaries() {
  #expect(DisplayFormat.statusRate(0) == "0 B/s")
  #expect(DisplayFormat.statusRate(999.4) == "999 B/s")
  #expect(DisplayFormat.statusRate(999.5) == "1.00 KB/s")
  #expect(DisplayFormat.statusRate(9_996) == "10.0 KB/s")
  #expect(DisplayFormat.statusRate(99_960) == "100 KB/s")
  #expect(DisplayFormat.statusRate(999_500) == "1.00 MB/s")
  #expect(DisplayFormat.statusRate(12_345_678) == "12.3 MB/s")
}

@Test func statusRateHandlesBitsAndInvalidInputsWithoutGrowing() {
  #expect(DisplayFormat.statusRate(125, bits: true) == "1.00 Kbps")
  #expect(DisplayFormat.statusRate(125_000_000, bits: true) == "1.00 Gbps")
  #expect(DisplayFormat.statusRate(-1) == "0 B/s")
  #expect(DisplayFormat.statusRate(.nan) == "—")
  #expect(DisplayFormat.statusRate(.infinity) == "—")
  #expect(DisplayFormat.statusRate(.greatestFiniteMagnitude, bits: true) == "999+ Tbps")
}

@Test func detailFormatsRescaleAfterRoundingInsteadOfGrowingAFourthDigit() {
  #expect(DisplayFormat.rate(999.5) == "1.0 KB/s")
  #expect(DisplayFormat.rate(999_500) == "1.0 MB/s")
  #expect(DisplayFormat.rate(999_950) == "1.0 MB/s")
  #expect(DisplayFormat.rate(99_960) == "100 KB/s")
  #expect(DisplayFormat.bytes(999) == "999 B")
  #expect(DisplayFormat.bytes(999_500) == "1.0 MB")
  #expect(DisplayFormat.bytes(999_950) == "1.0 MB")
  #expect(DisplayFormat.bytes(UInt64.max) == "999+ TB")
}

@Test func detailFormatsCapAtTheLargestUnitAndTreatInvalidInputAsZero() {
  #expect(DisplayFormat.rate(.nan) == "0 B/s")
  #expect(DisplayFormat.rate(.infinity) == "0 B/s")
  #expect(DisplayFormat.rate(-1) == "0 B/s")
  #expect(DisplayFormat.rate(.greatestFiniteMagnitude) == "999+ TB/s")
  #expect(DisplayFormat.bytes(0) == "0 B")
}

@Test func detailFormattingRoundsDecimallyHalfUp() {
  // The shared engine rounds with `.rounded()` (half away from zero); the old printf path
  // rounded binary half-even. These five labels differ by one in the last digit; every other
  // sampled value and the whole statusRate surface stayed identical.
  #expect(DisplayFormat.rate(0.5) == "1 B/s")
  #expect(DisplayFormat.rate(1_150) == "1.2 KB/s")
  #expect(DisplayFormat.rate(124_500) == "125 KB/s")
  #expect(DisplayFormat.rate(99_950) == "100 KB/s")
  #expect(DisplayFormat.bytes(1_150) == "1.2 KB")
  #expect(DisplayFormat.statusRate(1_150) == "1.15 KB/s")
}
