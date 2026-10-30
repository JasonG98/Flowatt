import AppKit
import FlowattCore
import Testing

@testable import Flowatt

// MARK: - A1: presentation values and the write-on-change gate

@Test @MainActor func networkPresentationIsEqualWhileNothingChanges() {
  let sample = NetworkSample()
  let first = NetworkMenuBarPresentation.make(network: sample, error: nil, bits: false)
  let second = NetworkMenuBarPresentation.make(network: sample, error: nil, bits: false)
  #expect(first == second)
  #expect(first.display.download == "0 B/s")
  #expect(first.display.upload == "0 B/s")
  #expect(first.display.length == 70)
  #expect(first.text.accessibilityLabel == "Flowatt 网络，下载 0 B/s，上传 0 B/s")
}

@Test @MainActor func networkPresentationChangesWithUnitsAndErrorState() {
  let sample = NetworkSample()
  let bytes = NetworkMenuBarPresentation.make(network: sample, error: nil, bits: false)
  let bits = NetworkMenuBarPresentation.make(network: sample, error: nil, bits: true)
  #expect(bytes != bits)
  #expect(bits.display.download == "0 bps")
  #expect(bits.text.accessibilityLabel == "Flowatt 网络，下载 0 bps，上传 0 bps")

  let failed = NetworkMenuBarPresentation.make(
    network: sample, error: "网络读取失败", bits: false)
  #expect(failed != bytes)
  #expect(failed.display.download == "—")
  #expect(failed.display.upload == "—")
  #expect(failed.text.accessibilityLabel == "Flowatt 网络，数据暂不可用")
}

@Test @MainActor func networkImageAndItemWidthStayAtCurrentContract() {
  // D 渲染：网络图改为预栅格化 + 圆点烘焙，因此不再是模板图（自管理深浅色）。
  let image = NetworkStatusImage.make(
    .init(download: "999+ TB/s", upload: "999+ TB/s", downloadActive: true, uploadActive: true))
  #expect(image.size == NSSize(width: 62, height: 22))
  #expect(!image.isTemplate)
  #expect(NetworkMenuBarPresentation.length == 70)
  #expect(NetworkMenuBarPresentation.toolTip.contains("点击查看详情"))
}

@Test @MainActor func powerPresentationSeparatesImageValueFromPreciseText() {
  let stable = PowerMenuBarPresentation.make(watts: 16.2, forced: false, source: "SMC · PSTR")
  let repeatValue = PowerMenuBarPresentation.make(
    watts: 16.2, forced: false, source: "SMC · PSTR")
  #expect(stable == repeatValue)
  #expect(stable.display.value == "16")
  #expect(stable.text.accessibilityLabel == "Flowatt 整机功耗 16.2 W")
  #expect(stable.text.toolTip == "Flowatt 功率 · 16.2 W · SMC · PSTR")

  // A sub-integer reading keeps the same image value but must refresh the precise hover text.
  let finer = PowerMenuBarPresentation.make(watts: 16.4, forced: false, source: "SMC · PSTR")
  #expect(finer.display == stable.display)
  #expect(finer.text != stable.text)

  // Forced cooling swaps both the value/icon decision and the accessibility wording.
  let forced = PowerMenuBarPresentation.make(watts: 16.2, forced: true, source: "SMC · PSTR")
  #expect(forced.display != stable.display)
  #expect(forced.text.accessibilityLabel.contains("风扇强制模式"))

  // Source changes only refresh the tooltip.
  let estimated = PowerMenuBarPresentation.make(
    watts: 16.2, forced: false, source: "根据电源与电池功率估算")
  #expect(estimated.display == stable.display)
  #expect(estimated.text != stable.text)
}

@Test @MainActor func powerPresentationHandlesMissingAndOutOfRangeValues() {
  let missing = PowerMenuBarPresentation.make(watts: nil, forced: false, source: "不可用")
  #expect(missing.display.value == "—")
  #expect(missing.text.accessibilityLabel == "Flowatt 整机功耗 — W")

  let capped = PowerMenuBarPresentation.make(watts: 99.6, forced: false, source: "SMC · PSTR")
  #expect(capped.display.value == "99+")

  let invalid = PowerMenuBarPresentation.make(
    watts: .infinity, forced: false, source: "SMC · PSTR")
  #expect(invalid.display.value == "—")
}

@Test @MainActor func powerItemWidthsStayStableAcrossDigitChangesAndForcedMode() {
  func length(value: String, forced: Bool = false) -> CGFloat {
    let display = PowerMenuBarPresentation.Display(value: value, forced: forced)
    return PowerMenuBarPresentation.length(forImage: PowerMenuBarPresentation.image(for: display))
  }
  let twoDigits = length(value: "16")
  let oneDigit = length(value: "7")
  #expect(twoDigits == oneDigit)
  #expect(twoDigits == 39)
  #expect(length(value: "16", forced: true) == 42)
  #expect(length(value: "99+") == 46)
}

@Test @MainActor func presentationGateWritesTheFirstValueAndEveryChangeExactlyOnce() {
  var gate = PresentationGate<NetworkMenuBarPresentation.Display>()
  let idle = NetworkMenuBarPresentation.Display(download: "0 B/s", upload: "0 B/s", length: 70)
  let busy = NetworkMenuBarPresentation.Display(
    download: "1.2 MB/s", upload: "3.4 KB/s", length: 70)

  let firstIdle = gate.shouldWrite(idle)
  #expect(firstIdle)
  let repeatedIdle = gate.shouldWrite(idle)
  #expect(!repeatedIdle)
  let firstBusy = gate.shouldWrite(busy)
  #expect(firstBusy)
  let repeatedBusy = gate.shouldWrite(busy)
  #expect(!repeatedBusy)
  let backToIdle = gate.shouldWrite(idle)
  #expect(backToIdle)
  #expect(gate.applied == idle)

  gate.reset()
  let afterReset = gate.shouldWrite(idle)
  #expect(afterReset)
}
