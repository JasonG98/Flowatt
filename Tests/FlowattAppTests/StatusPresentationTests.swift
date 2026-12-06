import AppKit
import FlowattCore
import Testing

@testable import Flowatt

private func sample(download: Double, upload: Double) -> NetworkSample {
  var network = NetworkSample()
  network.interfaces = [InterfaceRate(name: "en0", download: download, upload: upload)]
  return network
}

@Test @MainActor func mergedPresentationShowsThreeReadingsInOneItem() {
  let presentation = MergedMenuBarPresentation.make(
    network: sample(download: 1_200_000, upload: 34_000), error: nil, bits: false, watts: 17.2,
    forced: false, source: "SMC · PSTR", preference: .all)
  #expect(presentation.display.download == "1.20 MB/s")
  #expect(presentation.display.upload == "34.0 KB/s")
  #expect(presentation.display.powerValue == "17")
  #expect(presentation.display.downloadActive)
  #expect(presentation.display.uploadActive)
  #expect(presentation.display.mode == .all)
  #expect(MergedStatusImage.length(for: presentation.display.mode) == 118)
  #expect(presentation.text.accessibilityLabel.contains("下载 1.20 MB/s"))
  #expect(presentation.text.accessibilityLabel.contains("整机功耗 17.2 W"))
  #expect(presentation.text.toolTip.contains("左键查看详情"))
}

@Test @MainActor func mergedPresentationWidthsFollowContentMode() {
  let network = sample(download: 100, upload: 0)
  let all = MergedMenuBarPresentation.make(
    network: network, error: nil, bits: false, watts: 10, forced: false, source: "SMC",
    preference: .all)
  let networkOnly = MergedMenuBarPresentation.make(
    network: network, error: nil, bits: false, watts: 10, forced: false, source: "SMC",
    preference: .network)
  let powerOnly = MergedMenuBarPresentation.make(
    network: network, error: nil, bits: false, watts: 10, forced: false, source: "SMC",
    preference: .power)
  #expect(MergedStatusImage.length(for: all.display.mode) == 118)
  #expect(MergedStatusImage.length(for: networkOnly.display.mode) == 70)
  #expect(MergedStatusImage.length(for: powerOnly.display.mode) == 54)
  #expect(networkOnly.text.accessibilityLabel.contains("网速"))
  #expect(!networkOnly.text.accessibilityLabel.contains("整机功耗"))
  #expect(powerOnly.text.accessibilityLabel.contains("整机功耗"))
  #expect(!powerOnly.text.accessibilityLabel.contains("下载"))
  #expect(all.text.toolTip.contains("SMC"))
  #expect(!networkOnly.text.toolTip.contains("SMC"))
  #expect(powerOnly.text.toolTip.contains("SMC"))
}

@Test @MainActor func forcedCoolingAlwaysShowsPower() {
  let presentation = MergedMenuBarPresentation.make(
    network: sample(download: 10, upload: 10), error: nil, bits: false, watts: 30,
    forced: true, source: "SMC", preference: .network)
  #expect(presentation.display.mode == .all)
  #expect(MergedStatusImage.length(for: presentation.display.mode) == 118)
  #expect(presentation.display.forced)
  #expect(presentation.text.accessibilityLabel.contains("风扇强制模式"))

  let powerOnly = MergedMenuBarPresentation.make(
    network: sample(download: 10, upload: 10), error: nil, bits: false, watts: 30,
    forced: true, source: "SMC", preference: .power)
  #expect(powerOnly.display.mode == .power)
  #expect(MergedStatusImage.length(for: powerOnly.display.mode) == 54)
}

@Test @MainActor func mergedPresentationHandlesUnavailableData() {
  let network = NetworkSample()
  let failed = MergedMenuBarPresentation.make(
    network: network, error: "网络读取失败", bits: false, watts: nil, forced: false,
    source: "不可用", preference: .all)
  #expect(failed.display.download == "—")
  #expect(failed.display.upload == "—")
  #expect(failed.display.powerValue == "—")
  #expect(!failed.display.downloadActive)
  #expect(!failed.display.uploadActive)
  #expect(failed.text.accessibilityLabel.contains("数据暂不可用"))

  let pending = MergedMenuBarPresentation.make(
    network: network, error: nil, bits: true, watts: nil, forced: false,
    source: "不可用", preference: .network)
  #expect(pending.display.download == "—")
  #expect(pending.display.upload == "—")

  let bits = MergedMenuBarPresentation.make(
    network: sample(download: 0, upload: 0), error: nil, bits: true, watts: 10,
    forced: false, source: "SMC", preference: .all)
  #expect(bits.display.download == "0 bps")
}

@Test @MainActor func presentationGateWritesTheFirstValueAndEveryChangeExactlyOnce() {
  var gate = PresentationGate<MergedMenuBarPresentation.Display>()
  let idle = MergedMenuBarPresentation.Display(
    download: "0 B/s", upload: "0 B/s", powerValue: "10", downloadActive: false,
    uploadActive: false, forced: false, mode: .all)
  let busy = MergedMenuBarPresentation.Display(
    download: "1.2 MB/s", upload: "3.4 KB/s", powerValue: "10", downloadActive: true,
    uploadActive: true, forced: false, mode: .all)

  let firstIdle = gate.shouldWrite(idle)
  let repeatedIdle = gate.shouldWrite(idle)
  let firstBusy = gate.shouldWrite(busy)
  let repeatedBusy = gate.shouldWrite(busy)
  let changedBack = gate.shouldWrite(idle)
  #expect(firstIdle)
  #expect(!repeatedIdle)
  #expect(firstBusy)
  #expect(!repeatedBusy)
  #expect(changedBack)
  #expect(gate.applied == idle)

  gate.reset()
  let afterReset = gate.shouldWrite(idle)
  #expect(afterReset)
}
