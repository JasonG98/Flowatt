import FlowattC
import FlowattCore
import Foundation

/// Per-process network counters, read from the system `/usr/bin/nettop` tool.
///
/// macOS exposes no public per-process network counter API (`proc_pid_rusage` only carries disk
/// IO). `nettop` in one-shot logging mode prints a CSV snapshot of cumulative counters; a single
/// run costs roughly 15 ms, while its streaming mode is far too expensive for a menu bar app.
/// Sampling is only started while the network panel is open (see `AppNetworkUsageModel`).
public enum ProcessNetworkSource {
  /// One snapshot of every process that owns a socket, or nil when nettop cannot be run.
  ///
  /// `-n` disables reverse name resolution so the sampler never performs DNS lookups, and
  /// `-t external` excludes loopback traffic.
  public static func snapshot() -> [ProcessNetworkSample]? {
    let executable = URL(fileURLWithPath: "/usr/bin/nettop")
    guard FileManager.default.isExecutableFile(atPath: executable.path) else { return nil }
    let process = Process()
    process.executableURL = executable
    process.arguments = [
      "-P", "-n", "-x", "-c", "-t", "external", "-L", "1", "-s", "1",
      "-J", "bytes_in,bytes_out",
    ]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do {
      try process.run()
    } catch {
      return nil
    }
    // A single `-L 1` sample exits immediately; reading before waiting avoids pipe backpressure.
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { return nil }
    return ProcessNetworkCSV.parse(String(decoding: data, as: UTF8.self))
  }
}

public enum ProcessParentResolver {
  /// Parent pid via libproc (`proc_pidinfo`); -1 when the process is gone or not permitted.
  public static func parentPID(of pid: Int32) -> Int32 {
    fw_parent_pid(pid)
  }
}
