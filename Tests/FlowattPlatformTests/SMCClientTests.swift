import Testing
import os

@testable import FlowattPlatform

private enum SMCEvent: Equatable, Sendable {
  case open(UInt32)
  case close(UInt32)
  case read(UInt32)
  case payload(UInt32)
  case write(UInt32, [UInt8])
}

private struct SimulatedSMC: Sendable {
  let failure: @Sendable (SMCEvent) -> UInt32
  private let history = OSAllocatedUnfairLock(
    initialState: (generation: UInt32(0), events: [SMCEvent]()))

  init(failure: @escaping @Sendable (SMCEvent) -> UInt32) { self.failure = failure }
  var events: [SMCEvent] { history.withLock { $0.events } }
  private func result(_ event: SMCEvent) -> UInt32 {
    history.withLock { $0.events.append(event) }
    return failure(event)
  }
  var transport: SMCTransport {
    SMCTransport(
      open: { port in
        port.pointee = history.withLock {
          $0.generation += 1
          $0.events.append(.open($0.generation))
          return $0.generation
        }
        return 0
      },
      close: { _ = result(.close($0)) },
      read: { port, _, raw in
        // The reopened device advertises fpe2 instead of ui8 for the same test key.
        raw.pointee.type = port == 1 ? 0x7569_3820 : 0x6670_6532
        raw.pointee.size = port == 1 ? 1 : 2
        return result(.read(port))
      },
      readPayload: { port, _ in result(.payload(port)) },
      write: { port, raw in
        let bytes = withUnsafeBytes(of: raw.pointee.bytes) {
          Array($0.prefix(Int(raw.pointee.size)))
        }
        return result(.write(port, bytes))
      })
  }
}

@Test func staleFullReadReopensOnceAndUsesFreshMetadata() throws {
  let fixture = SimulatedSMC { $0 == .read(1) ? 0xE000_02CD : 0 }
  let client = SMCClient(transport: fixture.transport)
  defer { withExtendedLifetime(client) {} }
  #expect(try client.read("F0Tg").type == "fpe2")
  #expect(fixture.events == [.open(1), .read(1), .close(1), .open(2), .read(2)])
}

@Test func stalePayloadDropsMetadataForAllKeysOnThatConnection() throws {
  let fixture = SimulatedSMC { $0 == .payload(1) ? 0xE000_02C0 : 0 }
  let client = SMCClient(transport: fixture.transport)
  defer { withExtendedLifetime(client) {} }
  #expect(try client.read("F0Tg").type == "ui8 ")
  #expect(try client.read("F1Tg").type == "ui8 ")
  #expect(try client.read("F0Tg").type == "fpe2")
  #expect(try client.read("F1Tg").type == "fpe2")
  #expect(
    fixture.events == [
      .open(1), .read(1), .read(1), .payload(1), .close(1), .open(2), .read(2), .read(2),
    ])
}

@Test func staleWriteRechecksTheTypeAndReencodesBeforeRetrying() throws {
  let fixture = SimulatedSMC { $0 == .write(1, [10]) ? 0xE000_02BC : 0 }
  let client = SMCClient(transport: fixture.transport)
  defer { withExtendedLifetime(client) {} }
  try client.write("F0Tg", value: 10)
  #expect(
    fixture.events == [
      .open(1), .read(1), .write(1, [10]), .close(1), .open(2), .read(2), .write(2, [0, 40]),
    ])
}

@Test func failedRetryClosesTheStalePortAndSurfacesTheLastError() throws {
  let fixture = SimulatedSMC {
    switch $0 {
    case .read(1): 0xE000_02CD
    case .read(2): 0xE000_02BC
    default: 0
    }
  }
  let client = SMCClient(transport: fixture.transport)
  defer { withExtendedLifetime(client) {} }
  do {
    _ = try client.read("F0Tg")
    Issue.record("Both reads failed")
  } catch let error as SMCKeyError {
    #expect(error.result == 0xE000_02BC)
  }
  #expect(try client.read("F0Tg").type == "fpe2")
  #expect(
    fixture.events == [
      .open(1), .read(1), .close(1), .open(2), .read(2), .close(2), .open(3), .read(3),
    ])
}

@Test(arguments: [UInt32(0xE000_02F0), 0xE000_02C2])
func missingKeysAndInvalidArgumentsDoNotReopenThePort(errorCode: UInt32) {
  let fixture = SimulatedSMC { $0 == .read(1) ? errorCode : 0 }
  let client = SMCClient(transport: fixture.transport)
  defer { withExtendedLifetime(client) {} }
  #expect(throws: SMCKeyError.self) { try client.read("F0Tg") }
  #expect(throws: SMCKeyError.self) { try client.read("F0Tg") }
  let expected: [SMCEvent] =
    errorCode == 0xE000_02F0 ? [.open(1), .read(1)] : [.open(1), .read(1), .read(1)]
  #expect(fixture.events == expected)
}
