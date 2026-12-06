import FlowattCore
import Foundation
import ServiceManagement
import Testing

@testable import Flowatt

private actor RecordingSampler: AppSampling {
  enum Read: Equatable { case reset, network, compactPower, detailedPower }
  private(set) var reads: [Read] = []
  let beforeRead: @Sendable (Read) async -> Void
  let networkFails: Bool

  init(networkFails: Bool = false, beforeRead: @escaping @Sendable (Read) async -> Void = { _ in })
  {
    self.networkFails = networkFails
    self.beforeRead = beforeRead
  }

  func reset() { reads.append(.reset) }
  func interfaceNames() -> [String: String] { ["en0": "Ethernet"] }
  func networkSample(interface: String) async throws -> NetworkSample {
    reads.append(.network)
    await beforeRead(.network)
    if networkFails { throw CocoaError(.fileReadUnknown) }
    var sample = NetworkSample()
    sample.interfaces = [.init(name: "en0", download: 20, upload: 5)]
    sample.received = 250
    return sample
  }
  func powerSample(details: Bool) async -> PowerSample {
    let read: Read = details ? .detailedPower : .compactPower
    reads.append(read)
    await beforeRead(read)
    var sample = PowerSample()
    sample.systemWatts = details ? 30 : 15
    sample.detailsLoaded = details
    if details { sample.fanCount = 2 }
    return sample
  }
}

@MainActor private final class UnregisteredHelper: FanHelperClient {
  let registrationStatus = SMAppService.Status.notRegistered
  let hasCertificate = false
  func disconnect() {}
  func openSettings() { Issue.record("Unexpected helper setup") }
  func register() throws { throw CocoaError(.featureUnsupported) }
  func unregister(allowUnreachable: Bool) async throws -> HelperRemoval {
    throw CocoaError(.featureUnsupported)
  }
  func requestMaximum(duration: Double) async throws -> FanControlStatus {
    throw CocoaError(.featureUnsupported)
  }
  func renewMaximum(duration: Double) async throws -> FanControlStatus {
    throw CocoaError(.featureUnsupported)
  }
  func restore() async throws -> FanControlStatus { throw CocoaError(.featureUnsupported) }
  func status() async throws -> FanControlStatus { throw CocoaError(.featureUnsupported) }
}

@MainActor private func withModel(
  sampler: RecordingSampler, content: MenuBarContent, test: (AppModel) async -> Void
) async {
  await withTestPreferences(content) { preferences in
    let model = AppModel(
      sampler: sampler, preferences: preferences,
      fanControl: FanControlModel(helper: UnregisteredHelper()))
    await test(model)
    await model.terminate()
  }
}

@Test @MainActor func samplingPausesHiddenMetricsAndResetsTheNetworkBaseline() async {
  let sampler = RecordingSampler()
  await withModel(sampler: sampler, content: .all) { model in
    await model.sample()
    #expect(model.network.received == 250)
    #expect(model.power.systemWatts == 15)

    model.preferences.menuBarContent = .power
    model.configurationChanged()
    #expect(model.network.interfaces.isEmpty)
    #expect(model.network.received == 0)
    await model.sample()
    #expect(await sampler.reads == [.reset, .network, .compactPower, .reset, .compactPower])

    model.preferences.menuBarContent = .network
    model.configurationChanged()
    #expect(model.power.systemWatts == nil)
    await model.sample()
    #expect(
      await sampler.reads == [.reset, .network, .compactPower, .reset, .compactPower, .network])
    #expect(model.network.download == 20)
    #expect(model.power.systemWatts == nil)
  }
}

@Test @MainActor func hidingNetworkClearsTheLastSamplingError() async {
  await withModel(sampler: RecordingSampler(networkFails: true), content: .network) { model in
    await model.sample()
    #expect(model.networkError != nil)
    model.preferences.menuBarContent = .power
    model.configurationChanged()
    #expect(model.networkError == nil)
  }
}

@Test @MainActor func panelSamplesBothMetricsUntilItCloses() async {
  for content: MenuBarContent in [.network, .power] {
    await withModel(sampler: RecordingSampler(), content: content) { model in
      #expect(!model.isPanelOpen)
      model.openPanel()
      #expect(model.isPanelOpen)
      await model.sample()
      await model.preparePowerPanel()
      #expect(model.network.received == 250)
      #expect(model.power.systemWatts == 30)
      #expect(model.powerDetails.sample.detailsLoaded)

      model.closePanel()
      #expect(!model.isPanelOpen)
      #expect(!model.powerDetails.sample.detailsLoaded)
      if content == .network {
        #expect(model.network.received == 250)
        #expect(model.power.systemWatts == nil)
      } else {
        #expect(model.network.interfaces.isEmpty)
        #expect(model.power.systemWatts == 30)
      }
    }
  }
}

@Test @MainActor func settingsCanReadFanDetailsWhileMenuBarPowerIsHidden() async {
  await withTestPreferences(.network) { preferences in
    let fanControl = FanControlModel(helper: UnregisteredHelper())
    let loginItem = LoginItemController()
    let model = AppModel(
      sampler: RecordingSampler(), preferences: preferences, fanControl: fanControl,
      loginItem: loginItem)
    #expect(model.preferences === preferences)
    #expect(model.fanControl === fanControl)
    #expect(model.loginItem === loginItem)
    await model.preparePowerPanel()
    #expect(model.powerDetails.knownFanCount == 2)
    #expect(model.powerDetails.sample.detailsLoaded)
    #expect(model.power.systemWatts == nil)
    model.openPanel()
    #expect(!model.powerDetails.sample.detailsLoaded)
    #expect(model.powerDetails.knownFanCount == 2)
    model.closePanel()
    await model.terminate()
  }
}

@Test @MainActor func changingModesDuringAReadDiscardsTheOldResult() async {
  for reading: RecordingSampler.Read in [.network, .compactPower] {
    let started = AsyncStream<Void>.makeStream()
    let release = AsyncStream<Void>.makeStream()
    let sampler = RecordingSampler { read in
      guard read == reading else { return }
      started.continuation.finish()
      for await _ in release.stream {}
    }
    await withModel(sampler: sampler, content: .all) { model in
      let sampling = Task { await model.sample() }
      for await _ in started.stream {}
      model.preferences.menuBarContent = reading == .network ? .power : .network
      model.configurationChanged()
      model.preferences.menuBarContent = .all
      model.configurationChanged()
      release.continuation.finish()
      await sampling.value
      if reading == .network {
        #expect(model.network.interfaces.isEmpty)
        #expect(model.networkHistory.count == 0)
      } else {
        #expect(model.power.systemWatts == nil)
        #expect(model.powerHistory.count == 0)
      }
    }
  }
}

@Test @MainActor func wakingClearsBothHistoriesAndReadingsBeforeSamplingResumes() async {
  await withModel(sampler: RecordingSampler(), content: .all) { model in
    await model.sample()
    #expect(model.networkHistory.count == 1)
    #expect(model.powerHistory.count == 1)
    model.pause()
    model.wake()
    #expect(model.networkHistory.count == 0)
    #expect(model.powerHistory.count == 0)
    #expect(model.network.interfaces.isEmpty)
    #expect(model.power.systemWatts == nil)
  }
}
