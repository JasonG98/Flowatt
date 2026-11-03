import Darwin
import Foundation
import Testing

@testable import FlowattPlatform

@Test func parentPIDResolvesThroughLibproc() {
  let pid = getpid()
  let parent = ProcessParentResolver.parentPID(of: pid)
  #expect(parent > 0)
  #expect(parent != pid)
  #expect(ProcessParentResolver.parentPID(of: -1) == -1)
}
