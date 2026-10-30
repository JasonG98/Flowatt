import FlowattCore
import Foundation
import Observation

/// One in-memory snapshot, refreshed on demand. Concurrent requests share one hardware read.
@Observable final class PowerDetailStore {
  private(set) var sample = PowerSample()
  private(set) var knownFanCount: Int?
  @ObservationIgnored private let read: () async -> PowerSample
  @ObservationIgnored private var task: Task<Void, Never>?
  @ObservationIgnored private var generation = 0

  init(read: @escaping () async -> PowerSample) { self.read = read }

  func refresh() async {
    if let task {
      await task.value
      return
    }
    generation += 1
    let token = generation
    let pending = Task { [weak self] in
      guard let self else { return }
      let result = await read()
      guard token == generation, !Task.isCancelled else { return }
      sample = result
      // Preserve hardware layout through a temporary sensor failure, not stale readings.
      if let count = result.fanCount { knownFanCount = count }
      task = nil
    }
    task = pending
    await pending.value
  }

  func invalidate() {
    generation += 1
    task?.cancel()
    task = nil
    sample = PowerSample()
  }
}
