import FlowattC
import Foundation

public struct HardwareError: LocalizedError, Sendable {
  public let message: String
  public init(_ message: String) { self.message = message }
  public var errorDescription: String? { message }
}

public struct SMCReading: Sendable, Codable {
  public let key: String
  public let type: String
  public let bytes: [UInt8]
  public var value: Double? { SMCCodec.decode(type: type, bytes: bytes) }
}

/// Separates "the SMC has no such key" from a failed read, so callers can skip optional keys
/// without swallowing a transient I/O error. Error text matches the previous messages.
public struct SMCKeyError: LocalizedError, Sendable {
  public let key: String
  /// Result from the probe, or nil when the missing-key cache short-circuited the read.
  public let result: UInt32?
  public init(key: String, result: UInt32?) {
    self.key = key
    self.result = result
  }
  public var isMissing: Bool { result == nil || result == 0xE000_02F0 }
  public var errorDescription: String? {
    result.map { "SMC \(key)：0x\(String($0, radix: 16))" } ?? "SMC \(key) 不可用"
  }
}

public protocol SMCReadingSource: Sendable { func read(_ key: String) throws -> SMCReading }

extension SMCReadingSource {
  /// NIL only for keys the SMC reports absent. Read failures and other errors are rethrown.
  func readIfPresent(_ key: String) throws -> SMCReading? {
    do { return try read(key) } catch let error as SMCKeyError where error.isMissing { return nil }
  }
}

/// Internal to Platform: the public hardware adapter exposes only maximum/automatic writes,
/// so no arbitrary SMC write can be reached from the App target.
protocol SMCWriteSource: SMCReadingSource { func write(_ key: String, value: Double) throws }

/// NSLock serializes the connection, missing-key cache and every C I/O call.
public final class SMCClient: SMCWriteSource, @unchecked Sendable {
  private let lock = NSLock()
  private var connection: UInt32 = 0
  private var missing = Set<String>()
  private var metadata: [String: (type: UInt32, size: UInt32)] = [:]
  public init() {}
  deinit { fw_smc_close(connection) }

  public func read(_ key: String) throws -> SMCReading {
    try lock.withLock {
      guard !missing.contains(key) else { throw SMCKeyError(key: key, result: nil) }
      try open()
      var raw = FWSMCValue()
      raw.key = try code(key)
      let result: UInt32
      if let cached = metadata[key] {
        raw.type = cached.type
        raw.size = cached.size
        result = fw_smc_read_payload(connection, &raw)
      } else {
        result = fw_smc_read(connection, raw.key, &raw)
      }
      if result == 0xE000_02F0 { missing.insert(key) }
      guard result == 0 else {
        metadata.removeValue(forKey: key)
        throw SMCKeyError(key: key, result: result)
      }
      metadata[key] = (raw.type, raw.size)
      let bytes = withUnsafeBytes(of: raw.bytes) { Array($0.prefix(Int(raw.size))) }
      return SMCReading(key: key, type: string(raw.type), bytes: bytes)
    }
  }

  // Internal to Platform. The public hardware adapter exposes only maximum/automatic.
  func write(_ key: String, value: Double) throws {
    let reading = try read(key)
    guard let encoded = SMCCodec.encode(value, type: reading.type),
      encoded.count == reading.bytes.count
    else {
      throw HardwareError("不支持的 SMC 类型 \(key): \(reading.type)")
    }
    try lock.withLock {
      var raw = FWSMCValue()
      raw.key = try code(key)
      raw.type = try code(reading.type)
      raw.size = UInt32(encoded.count)
      withUnsafeMutableBytes(of: &raw.bytes) { $0.copyBytes(from: encoded) }
      let result = fw_smc_write(connection, &raw)
      guard result == 0 else { throw HardwareError("写入 \(key) 失败：0x\(String(result, radix: 16))") }
    }
  }
  private func open() throws {
    if connection != 0 { return }
    let result = fw_smc_open(&connection)
    guard result == 0 else {
      connection = 0
      throw HardwareError("AppleSMC 连接失败：0x\(String(result, radix: 16))")
    }
  }
  private func code(_ value: String) throws -> UInt32 {
    guard value.utf8.count == 4 else { throw HardwareError("无效的 SMC key") }
    return value.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
  }
  private func string(_ value: UInt32) -> String {
    String(bytes: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }, encoding: .ascii)
      ?? ""
  }
}
