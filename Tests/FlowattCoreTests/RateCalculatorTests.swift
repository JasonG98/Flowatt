import Testing

@testable import FlowattCore

@Test func ratesUseElapsedTimeAndIndependentInterfaces() {
  var calculator = RateCalculator()
  #expect(calculator.sample([.init(name: "en0", received: 100, sent: 200)], at: 1).download == 0)
  let result = calculator.sample(
    [
      .init(name: "en0", received: 2100, sent: 700),
      .init(name: "en1", received: 9_000_000, sent: 4),
    ], at: 3)
  #expect(result.download == 1000)
  #expect(result.upload == 250)
  #expect(result.interfaces.first(where: { $0.name == "en1" })?.download == 0)
}

@Test func sleepResetAndCounterRollbackDoNotSpike() {
  var calculator = RateCalculator()
  _ = calculator.sample([.init(name: "en0", received: 1_000_000, sent: 200)], at: 1)
  #expect(calculator.sample([.init(name: "en0", received: 10, sent: 400)], at: 2).download == 0)
  #expect(
    calculator.sample([.init(name: "en0", received: 8_000_000, sent: 9000)], at: 100).download == 0)
  calculator.reset()
  #expect(
    calculator.sample([.init(name: "en0", received: 9_000_000, sent: 10000)], at: 101).download == 0
  )
}

@Test func wrapOnlyAppliesNear32BitBoundary() {
  #expect(RateCalculator.delta(20, from: UInt64(UInt32.max) - 9, bits: 32) == 30)
  #expect(RateCalculator.delta(20, from: 4000, bits: 32) == nil)
  #expect(RateCalculator.delta(20, from: UInt64.max - 9) == nil)
  #expect(RateCalculator.delta(20, from: UInt64.max - 9, bits: 32) == nil)
}

@Test func disappearingAndDownInterfacesEstablishNewBaseline() {
  var calculator = RateCalculator()
  _ = calculator.sample([.init(name: "en0", received: 100, sent: 100)], at: 1)
  _ = calculator.sample([], at: 2)
  #expect(
    calculator.sample([.init(name: "en0", received: 50000, sent: 50000)], at: 3).download == 0)
  _ = calculator.sample([.init(name: "en0", received: 60000, sent: 60000, isUp: false)], at: 4)
  #expect(
    calculator.sample([.init(name: "en0", received: 90000, sent: 90000)], at: 5).download == 0)
}

@Test func ringKeepsChronologicalTailAtFixedCapacity() {
  var buffer = RingBuffer<Int>(capacity: 3)
  for item in 0..<1000 { buffer.append(item) }
  #expect(buffer.count == 3)
  #expect(buffer.elements == [997, 998, 999])
  buffer.removeAll()
  buffer.append(7)
  #expect(buffer.elements == [7])
}

@Test func unitFormattingIsDecimalAndFinite() {
  #expect(
    DisplayFormat.rate(1_250_000) == "1.2 MB/s" || DisplayFormat.rate(1_250_000) == "1.3 MB/s")
  #expect(DisplayFormat.rate(1_000_000, bits: true) == "8.0 Mbps")
  #expect(DisplayFormat.rate(.nan) == "0 B/s")
  #expect(DisplayFormat.watts(nil) == "— W")
}
