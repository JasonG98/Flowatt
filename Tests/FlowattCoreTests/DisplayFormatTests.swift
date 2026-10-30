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
