import Testing

@testable import FlowattCore

@Test func powerUsesDirectMeasurementThenCorrectSignedFallback() {
  let direct = PowerMath.system(direct: 12, dcIn: 60, battery: 40, external: true)
  #expect(direct.watts == 12 && !direct.estimated)
  #expect(PowerMath.system(direct: nil, dcIn: 60, battery: 40, external: true).watts == 20)
  #expect(PowerMath.system(direct: nil, dcIn: 20, battery: -5, external: true).watts == 25)
  #expect(PowerMath.system(direct: nil, dcIn: nil, battery: -12, external: false).watts == 12)
}

@Test func unknownOrInvalidPowerIsNeverZero() {
  #expect(PowerMath.system(direct: 0, dcIn: nil, battery: nil, external: true).watts == nil)
  #expect(PowerMath.system(direct: .nan, dcIn: 10, battery: 20, external: true).watts == nil)
  #expect(PowerMath.system(direct: nil, dcIn: nil, battery: 5, external: false).watts == nil)
}
