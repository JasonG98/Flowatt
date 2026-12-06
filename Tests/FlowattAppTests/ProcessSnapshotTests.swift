import FlowattCore
import Foundation
import Testing

@testable import Flowatt
@testable import FlowattPlatform

@Test @MainActor func stoppingAppUsageSamplingReapsItsChild() async throws {
  let child = Process()
  let input = Pipe()
  child.executableURL = URL(fileURLWithPath: "/bin/cat")
  child.standardInput = input
  let finished = AsyncStream<Void>.makeStream()
  let model = AppNetworkUsageModel {
    let samples = await ProcessNetworkSource.snapshot(process: child, timeout: .seconds(5))
    #expect(samples == nil)
    finished.continuation.finish()
    return samples
  }
  model.start()
  let deadline = ContinuousClock.now + .seconds(3)
  while !child.isRunning, ContinuousClock.now < deadline { await Task.yield() }
  try #require(child.isRunning)
  let queued = Process()
  queued.executableURL = URL(fileURLWithPath: "/bin/echo")
  #expect(await ProcessNetworkSource.snapshot(process: queued, timeout: .milliseconds(20)) == nil)
  #expect(child.isRunning)
  model.stop()
  try input.fileHandleForWriting.close()
  for await _ in finished.stream {}
  #expect(!child.isRunning)
  #expect(child.terminationReason == .uncaughtSignal)
}

@Test func timedOutSnapshotReapsItsChildAndTheNextSnapshotCanRun() async throws {
  let slow = Process()
  slow.executableURL = URL(fileURLWithPath: "/bin/sleep")
  slow.arguments = ["5"]
  #expect(await ProcessNetworkSource.snapshot(process: slow, timeout: .seconds(1)) == nil)
  try #require(slow.processIdentifier > 0)
  #expect(!slow.isRunning)
  #expect(slow.terminationReason == .uncaughtSignal)

  let next = Process()
  next.executableURL = URL(fileURLWithPath: "/bin/echo")
  next.arguments = ["example.42,103,57,"]
  let samples = await ProcessNetworkSource.snapshot(process: next, timeout: .seconds(3))
  #expect(samples == [.init(pid: 42, name: "example", bytesReceived: 103, bytesSent: 57)])
}
