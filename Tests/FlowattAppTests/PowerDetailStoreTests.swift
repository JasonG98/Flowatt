import FlowattCore
import Foundation
import Testing

@testable import Flowatt

@MainActor private final class DetailReader {
  var replies: [CheckedContinuation<PowerSample, Never>] = []
  func read() async -> PowerSample {
    await withCheckedContinuation { replies.append($0) }
  }
  func waitForReads(_ count: Int) async {
    let deadline = ContinuousClock.now + .seconds(2)
    while replies.count < count && ContinuousClock.now < deadline {
      await Task.yield()
    }
    #expect(replies.count == count)
  }
}

@Test @MainActor func openingAndSamplingShareOneDetailRead() async {
  let reader = DetailReader()
  let store = PowerDetailStore { await reader.read() }
  let opening = Task { await store.refresh() }
  await reader.waitForReads(1)
  var samplingStarted = false
  let sampling = Task {
    samplingStarted = true
    await store.refresh()
  }
  while !samplingStarted { await Task.yield() }
  var result = PowerSample()
  result.detailsLoaded = true
  result.systemWatts = 18
  reader.replies[0].resume(returning: result)
  await opening.value
  await sampling.value
  #expect(reader.replies.count == 1)
  #expect(store.sample.detailsLoaded)
  #expect(store.sample.systemWatts == 18)
}

@Test @MainActor func latePreSleepReadCannotReplaceNewDetails() async {
  let reader = DetailReader()
  let store = PowerDetailStore { await reader.read() }
  let beforeSleep = Task { await store.refresh() }
  await reader.waitForReads(1)
  store.invalidate()
  let afterWake = Task { await store.refresh() }
  await reader.waitForReads(2)
  var current = PowerSample()
  current.systemWatts = 24
  reader.replies[1].resume(returning: current)
  await afterWake.value
  var old = PowerSample()
  old.systemWatts = 12
  reader.replies[0].resume(returning: old)
  await beforeSleep.value
  #expect(store.sample.systemWatts == 24)
}

@Test @MainActor func missingSensorsKeepHardwareLayoutWithoutStaleReadings() async {
  var next = PowerSample()
  next.fanCount = 2
  next.fans = [FanSample(id: 0, current: 2000, minimum: 1200, maximum: 6000)]
  next.battery = BatterySample()
  next.battery?.percent = 80
  let store = PowerDetailStore { next }
  await store.refresh()
  #expect(store.knownFanCount == 2)
  next = PowerSample()
  await store.refresh()
  #expect(store.knownFanCount == 2)
  #expect(store.sample.fans.isEmpty)
  #expect(store.sample.battery == nil)
  store.invalidate()
  #expect(store.knownFanCount == 2)
  #expect(!store.sample.detailsLoaded)
}
