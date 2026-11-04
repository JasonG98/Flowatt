import FlowattShared
import Foundation
import Testing

@testable import Flowatt

@Test @MainActor func unavailableHelperReturnsXPCErrorWithoutCrashing() async {
  // This unregistered, unprivileged service exercises Foundation's real background XPC error
  // callback without connecting to the installed helper or writing to hardware.
  let name = "io.flowatt.tests.unavailable.\(UUID().uuidString)"
  let connection = NSXPCConnection(machServiceName: name)
  connection.remoteObjectInterface = NSXPCInterface(with: FlowattHelperProtocol.self)
  connection.resume()
  defer { connection.invalidate() }

  do {
    _ = try await HelperClient.sendRequest(on: connection) { $0.readStatus(reply: $1) }
    Issue.record("An unavailable XPC service unexpectedly replied")
  } catch {
    // The three-second timeout is a different error; it must not hide a missing XPC callback.
    #expect((error as NSError).domain == NSCocoaErrorDomain)
  }
}
