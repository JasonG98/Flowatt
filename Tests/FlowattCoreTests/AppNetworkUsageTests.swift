import Testing

@testable import FlowattCore

private let header = ",bytes_in,bytes_out,"

@Test func parsesNettopCSVAndSkipsHeader() {
  let text = """
    \(header)
    Google Chrome H.90983,235323,64951,
    WeChat.2374,89001,44447,
    Codex (Service).1905,79363218,92730,
    """
  let samples = ProcessNetworkCSV.parse(text)
  #expect(samples.count == 3)
  #expect(samples[0].pid == 90983)
  #expect(samples[0].name == "Google Chrome H")
  #expect(samples[0].bytesReceived == 235323)
  #expect(samples[0].bytesSent == 64951)
  #expect(samples[1].name == "WeChat")
  #expect(samples[2].name == "Codex (Service)")
}

@Test func parseToleratesEmptyAndMalformedLines() {
  let text = """
    \(header)
    a.1,1,2,
    broken,
    b.2,not-a-number,4,
    c.3,5,6
    """
  let samples = ProcessNetworkCSV.parse(text)
  #expect(samples.count == 2)
  #expect(samples.map(\.pid) == [1, 3])
}

@Test func trackerOnlyReportsRatesAfterBaseline() {
  var tracker = ProcessNetworkTracker()
  #expect(
    tracker.ingest([.init(pid: 1, name: "a", bytesReceived: 100, bytesSent: 10)], at: 1) == [])
  let rates = tracker.ingest(
    [.init(pid: 1, name: "a", bytesReceived: 300, bytesSent: 30)], at: 3)
  #expect(rates.count == 1)
  #expect(rates[0].download == 100)
  #expect(rates[0].upload == 10)
}

@Test func trackerSkipsNewProcessesAndCounterRollbacks() {
  var tracker = ProcessNetworkTracker()
  _ = tracker.ingest(
    [
      .init(pid: 1, name: "a", bytesReceived: 100, bytesSent: 100),
      .init(pid: 2, name: "b", bytesReceived: 1_000, bytesSent: 1_000),
    ], at: 1)
  let rates = tracker.ingest(
    [
      .init(pid: 1, name: "a", bytesReceived: 50, bytesSent: 100),
      .init(pid: 2, name: "b", bytesReceived: 1_500, bytesSent: 1_200),
      .init(pid: 3, name: "c", bytesReceived: 9_000, bytesSent: 9_000),
    ], at: 3)
  #expect(rates.count == 1)
  #expect(rates[0].pid == 2)
  #expect(rates[0].download == 250)
  #expect(rates[0].upload == 100)
}

@Test func trackerIgnoresLongGapsAndResets() {
  var tracker = ProcessNetworkTracker()
  _ = tracker.ingest([.init(pid: 1, name: "a", bytesReceived: 0, bytesSent: 0)], at: 1)
  #expect(
    tracker.ingest([.init(pid: 1, name: "a", bytesReceived: 100, bytesSent: 100)], at: 30)
      .isEmpty)
  tracker.reset()
  #expect(
    tracker.ingest([.init(pid: 1, name: "a", bytesReceived: 200, bytesSent: 200)], at: 31)
      .isEmpty)
}

@Test func recycledPIDStartsANewBaselineEvenWhenCountersIncreased() {
  var tracker = ProcessNetworkTracker()
  _ = tracker.ingest([.init(pid: 42, name: "old", bytesReceived: 20, bytesSent: 30)], at: 1)
  let first = tracker.ingest(
    [.init(pid: 42, name: "new", bytesReceived: 500, bytesSent: 600)], at: 3)
  #expect(first.isEmpty)
  let next = tracker.ingest(
    [.init(pid: 42, name: "new", bytesReceived: 540, bytesSent: 620)], at: 5)
  #expect(next == [.init(pid: 42, name: "new", download: 20, upload: 10)])
}

@Test func reducerGroupsProcessesByApplication() {
  let identities: [Int32: AppNetworkIdentity] = [
    1: .init(id: "com.google.Chrome", name: "Google Chrome"),
    2: .init(id: "com.google.Chrome", name: "Google Chrome"),
    3: .init(id: "com.tencent.xinWeChat", name: "微信"),
  ]
  let rates: [ProcessNetworkRate] = [
    .init(pid: 1, name: "Chrome", download: 100, upload: 10),
    .init(pid: 2, name: "Chrome Helper", download: 300, upload: 20),
    .init(pid: 3, name: "WeChat", download: 50, upload: 5),
  ]
  let top = AppNetworkUsageReducer.top(rates, identities: identities)
  #expect(top.count == 2)
  #expect(top[0].identity.name == "Google Chrome")
  #expect(top[0].download == 400)
  #expect(top[0].upload == 30)
}

@Test func reducerLimitsResultsAndBreaksTiesByName() {
  let identities: [Int32: AppNetworkIdentity] = [
    1: .init(id: "a", name: "Alpha"),
    2: .init(id: "b", name: "Beta"),
    3: .init(id: "c", name: "Gamma"),
    4: .init(id: "d", name: "Zero"),
  ]
  let rates: [ProcessNetworkRate] = [
    .init(pid: 1, name: "a", download: 10, upload: 0),
    .init(pid: 2, name: "b", download: 10, upload: 0),
    .init(pid: 3, name: "c", download: 20, upload: 0),
    .init(pid: 4, name: "d", download: 0, upload: 0),
  ]
  let top = AppNetworkUsageReducer.top(rates, identities: identities, limit: 2)
  #expect(top.count == 2)
  #expect(top[0].identity.name == "Gamma")
  #expect(top[1].identity.name == "Alpha")
  #expect(AppNetworkUsageReducer.top(rates, identities: identities, limit: 0).isEmpty)
}
