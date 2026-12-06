import FlowattC
import Foundation
import IOKit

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
  private let writing: Bool
  public init(key: String, result: UInt32?, writing: Bool = false) {
    self.key = key
    self.result = result
    self.writing = writing
  }
  public var isMissing: Bool { result == nil || result == UInt32(bitPattern: kIOReturnNotFound) }
  public var errorDescription: String? {
    guard let result else { return "SMC \(key) 不可用" }
    let prefix = writing ? "写入 \(key) 失败" : "SMC \(key)"
    return "\(prefix)：0x\(String(result, radix: 16))"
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

struct SMCTransport: Sendable {
  var open: @Sendable (UnsafeMutablePointer<UInt32>) -> UInt32 = fw_smc_open
  var close: @Sendable (UInt32) -> Void = fw_smc_close
  var read: @Sendable (UInt32, UInt32, UnsafeMutablePointer<FWSMCValue>) -> UInt32 = fw_smc_read
  var readPayload: @Sendable (UInt32, UnsafeMutablePointer<FWSMCValue>) -> UInt32 =
    fw_smc_read_payload
  var write: @Sendable (UInt32, UnsafePointer<FWSMCValue>) -> UInt32 = fw_smc_write
}

/// NSLock serializes the connection, missing-key cache and every C I/O call.
public final class SMCClient: SMCWriteSource, @unchecked Sendable {
  private let lock = NSLock()
  private let transport: SMCTransport
  private var connection: UInt32 = 0
  private var missing = Set<String>()
  private var metadata: [String: (type: UInt32, size: UInt32)] = [:]
  public convenience init() { self.init(transport: SMCTransport()) }
  init(transport: SMCTransport) { self.transport = transport }
  deinit { if connection != 0 { transport.close(connection) } }

  public func read(_ key: String) throws -> SMCReading {
    try withConnection { try readLocked(key) }
  }

  private func readLocked(_ key: String) throws -> SMCReading {
    guard !missing.contains(key) else { throw SMCKeyError(key: key, result: nil) }
    var raw = FWSMCValue()
    raw.key = try code(key)
    let result: UInt32
    if let cached = metadata[key] {
      raw.type = cached.type
      raw.size = cached.size
      result = transport.readPayload(connection, &raw)
    } else {
      result = transport.read(connection, raw.key, &raw)
    }
    guard result == 0 else {
      let error = SMCKeyError(key: key, result: result)
      if error.isMissing { missing.insert(key) }
      metadata.removeValue(forKey: key)
      throw error
    }
    metadata[key] = (raw.type, raw.size)
    let bytes = withUnsafeBytes(of: raw.bytes) { Array($0.prefix(Int(raw.size))) }
    return SMCReading(key: key, type: string(raw.type), bytes: bytes)
  }

  // Internal to Platform. The public hardware adapter exposes only maximum/automatic.
  func write(_ key: String, value: Double) throws {
    try withConnection {
      let reading = try readLocked(key)
      guard let encoded = SMCCodec.encode(value, type: reading.type),
        encoded.count == reading.bytes.count
      else { throw HardwareError("不支持的 SMC 类型 \(key): \(reading.type)") }
      var raw = FWSMCValue()
      raw.key = try code(key)
      raw.type = try code(reading.type)
      raw.size = UInt32(encoded.count)
      withUnsafeMutableBytes(of: &raw.bytes) { $0.copyBytes(from: encoded) }
      let result = transport.write(connection, &raw)
      guard result == 0 else { throw SMCKeyError(key: key, result: result, writing: true) }
    }
  }

  private func withConnection<Value>(_ operation: () throws -> Value) throws -> Value {
    try lock.withLock {
      var retried = false
      while true {
        try open()
        do { return try operation() } catch let error as SMCKeyError
          where !error.isMissing && error.result != UInt32(bitPattern: kIOReturnBadArgument)
        {
          transport.close(connection)
          connection = 0
          metadata.removeAll()
          missing.removeAll()
          if retried { throw error }
          retried = true
        }
      }
    }
  }
  private func open() throws {
    if connection != 0 { return }
    let result = transport.open(&connection)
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
