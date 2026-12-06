import Darwin
import FlowattC
import FlowattCore
import Foundation
import Synchronization

/// Per-process network counters, read from the system `/usr/bin/nettop` tool.
///
/// macOS exposes no public per-process network counter API (`proc_pid_rusage` only carries disk
/// IO). `nettop` in one-shot logging mode prints a CSV snapshot of cumulative counters; a single
/// run costs roughly 15 ms, while its streaming mode is far too expensive for a menu bar app.
/// Sampling is only started while the network panel is open (see `AppNetworkUsageModel`).
public enum ProcessNetworkSource {
  private struct SnapshotState {
    var cancelled = false
    var queued: CheckedContinuation<[ProcessNetworkSample]?, Never>?
  }

  // A newly opened panel must wait until the previous panel's child has exited.
  private static let queue = DispatchQueue(label: "io.flowatt.nettop", qos: .utility)

  /// One snapshot of every process that owns a socket, or nil when nettop cannot be run.
  ///
  /// `-n` disables reverse name resolution so the sampler never performs DNS lookups, and
  /// `-t external` excludes loopback traffic.
  public static func snapshot(timeout: Duration = .seconds(3)) async -> [ProcessNetworkSample]? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
    process.arguments = [
      "-P", "-n", "-x", "-c", "-t", "external", "-L", "1", "-s", "1",
      "-J", "bytes_in,bytes_out",
    ]
    return await snapshot(process: process, timeout: timeout)
  }

  static func snapshot(process: Process, timeout: Duration) async -> [ProcessNetworkSample]? {
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    let state = Mutex(SnapshotState())
    @Sendable func cancel() {
      let queued = state.withLock { state in
        state.cancelled = true
        defer { state.queued = nil }
        return state.queued
      }
      // This one-shot reader has no state to flush, even if it is stuck or ignoring SIGTERM.
      if process.isRunning { kill(process.processIdentifier, SIGKILL) }
      queued?.resume(returning: nil)
    }
    let deadline = ContinuousClock.now + timeout
    let watchdog = Task {
      try await Task.sleep(until: deadline, clock: .continuous)
      cancel()
    }
    defer { watchdog.cancel() }
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        let queued = state.withLock { state in
          guard !state.cancelled else { return false }
          state.queued = continuation
          return true
        }
        guard queued else { return continuation.resume(returning: nil) }
        queue.async {
          if ContinuousClock.now >= deadline { return cancel() }
          let waiting = state.withLock { state in
            defer { state.queued = nil }
            return state.queued
          }
          guard let waiting else { return }
          do {
            try process.run()
          } catch {
            return waiting.resume(returning: nil)
          }
          // A close during launch cannot signal the child until run() publishes its PID.
          if state.withLock({ $0.cancelled }) { cancel() }
          // Drain the pipe before waiting so a full pipe cannot keep the child alive.
          let output = pipe.fileHandleForReading.readDataToEndOfFile()
          process.waitUntilExit()
          guard process.terminationStatus == 0, !state.withLock({ $0.cancelled }) else {
            return waiting.resume(returning: nil)
          }
          waiting.resume(
            returning: ProcessNetworkCSV.parse(String(decoding: output, as: UTF8.self)))
        }
      }
    } onCancel: {
      cancel()
    }
  }
}

public enum ProcessParentResolver {
  /// Parent pid via libproc (`proc_pidinfo`); -1 when the process is gone or not permitted.
  public static func parentPID(of pid: Int32) -> Int32 {
    fw_parent_pid(pid)
  }
}
