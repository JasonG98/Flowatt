import Testing
import os

@testable import FlowattPlatform

@Test(arguments: [false, true])
func sleepAcknowledgesOnceAfterRestorationOrItsDeadline(timeoutFirst: Bool) throws {
  typealias Completion = @Sendable () -> Void
  let restore = OSAllocatedUnfairLock<Completion?>(initialState: nil)
  let calls = OSAllocatedUnfairLock(initialState: 0)
  var deadline: Completion?
  let handler = PowerEvents.Handler { finish in restore.withLock { $0 = finish } }
  handler.deliver(acknowledge: { calls.withLock { $0 += 1 } }, scheduleTimeout: { deadline = $0 })
  #expect(calls.withLock { $0 } == 0)
  let finish = try #require(restore.withLock { $0 })
  let timeout = try #require(deadline)
  (timeoutFirst ? timeout : finish)()
  #expect(calls.withLock { $0 } == 1)
  (timeoutFirst ? finish : timeout)()
  finish()
  #expect(calls.withLock { $0 } == 1)
}

@Test func wakeDeliversRestorationWithoutSchedulingAnAcknowledgement() {
  let calls = OSAllocatedUnfairLock(initialState: 0)
  let handler = PowerEvents.Handler { finish in
    calls.withLock { $0 += 1 }
    finish()
  }
  handler.deliver(acknowledge: nil) { _ in Issue.record("Wake scheduled a sleep deadline") }
  #expect(calls.withLock { $0 } == 1)
}

@Test @MainActor func observerRetainsOnlyItsFirstSuccessfulRegistration() throws {
  final class Capture: Sendable {}
  let observer = PowerEvents()
  var registrations = 0
  var lifetime: Capture? = Capture()
  weak let retained = lifetime
  try observer.install(
    { [lifetime] _ in withExtendedLifetime(lifetime) {} },
    observe: { _, _ in
      registrations += 1
      return 0
    })
  lifetime = nil
  #expect(retained != nil)

  var duplicate: Capture? = Capture()
  weak let released = duplicate
  #expect(throws: HardwareError.self) {
    try observer.install(
      { [duplicate] _ in withExtendedLifetime(duplicate) {} },
      observe: { _, _ in
        registrations += 1
        return 0
      })
  }
  duplicate = nil
  withExtendedLifetime(observer) {
    #expect(retained != nil)
    #expect(released == nil)
    #expect(registrations == 1)
  }
}
