import AppKit
import FlowattCore

/// The single 560 pt detail panel: network on the left, power on the right.
///
/// Layout follows the merged-panel proposal:
/// headers → hero row → side-by-side charts → details (bandwidth top 3 + cumulative on the
/// left, power card on the right) → cooling (full width) → fan-control row → footer.
final class MergedPanelViewController: PanelContentViewController {
  private let networkHeader = PanelHeaderView(
    title: "网络", symbol: "arrow.up.arrow.down", accent: PanelPalette.download)
  private let powerHeader = PanelHeaderView(
    title: "功率", symbol: "bolt.fill", accent: PanelPalette.energy)

  private let downloadBlock = RateBlockView(
    title: "下载", symbol: "arrow.down", color: PanelPalette.download)
  private let uploadBlock = RateBlockView(
    title: "上传", symbol: "arrow.up", color: PanelPalette.upload)
  private let wattsValue = BigInstrumentValueView(value: "—", unit: "W", size: 48)
  private let wattsCaption = makeLabel(
    "整机功耗", font: PanelPalette.text(10), color: .secondaryLabelColor)
  private let batteryRing = BatteryRingView()

  private let networkChart = HistoryChartView(power: false)
  private let powerChart = HistoryChartView(power: true)

  private let appUsageHeading = SectionHeadingView(
    title: "带宽占用", symbol: "network", detail: "采样中…")
  private let appUsageRows = AppUsageRowsView()
  private let appUsageModel = AppNetworkUsageModel()
  private let cumulativeHeading = SectionHeadingView(
    title: "累计流量", symbol: "chart.bar.xaxis", detail: "自开机或接口重置")
  private let receivedCell = InstrumentCellView(title: "已下载")
  private let sentCell = InstrumentCellView(title: "已上传")

  private let powerHeading = SectionHeadingView(title: "电源", symbol: "powerplug")
  private let dcInCell = InstrumentCellView(title: "DC IN", symbol: "powerplug")
  private let batteryCell = InstrumentCellView(title: "电池功率", symbol: "battery.100percent")
  private let remainingRow = MetricRowView(title: "预计剩余")
  private let healthRow = MetricRowView(title: "健康度")
  private let voltageRow = MetricRowView(title: "电压")
  private let cyclesRow = MetricRowView(title: "循环")
  private let currentRow = MetricRowView(title: "电流")
  private let temperatureRow = MetricRowView(title: "电池温度")

  private let heatHeading = SectionHeadingView(title: "散热", symbol: "fan")
  private let fanGrid = makeVStack(spacing: 12)
  private let fanUnavailableLabel = makeLabel(
    "转速不可用", font: PanelPalette.text(11), color: .secondaryLabelColor)
  private let heatSection = makeVStack(spacing: 9)
  private let controlSection = makeVStack(spacing: 0)
  private lazy var fanControlCard = FanControlCardView(model: model)

  private var fanReadouts: [(id: Int, view: FanReadoutView)] = []
  private var renderedFanCount: Int? = -1
  private var heatSectionVisible = true

  override func buildContent() -> NSView {
    let content = makeVStack(spacing: 0)
    addFill(makeHeaderRow(), to: content, spacingAfter: 14)
    addFill(makeHeroRow(), to: content, spacingAfter: 18)
    addFill(makeChartsRow(), to: content, spacingAfter: 20)
    addFill(makeDetailRow(), to: content, spacingAfter: 18)
    buildHeatSection()
    addFill(heatSection, to: content, spacingAfter: 16)
    buildControlSection()
    addFill(controlSection, to: content, spacingAfter: 12)

    let outer = makeVStack(spacing: 12)
    addFill(content, to: outer)
    addFill(PanelFooterBar(actions: actions), to: outer)
    configureAppUsageCallbacks()
    return outer
  }

  override func startRefreshing() {
    super.startRefreshing()
    appUsageModel.start()
  }

  override func stopRefreshing() {
    appUsageModel.stop()
    super.stopRefreshing()
  }

  // MARK: - Layout

  private func makeHeaderRow() -> NSView {
    makeTwoColumnRow(networkHeader, powerHeader)
  }

  private func makeHeroRow() -> NSView {
    let rates = makeHStack(spacing: 20, alignment: .top)
    rates.distribution = .fillEqually
    addRow(downloadBlock, to: rates)
    addRow(uploadBlock, to: rates)
    let networkColumn = makeColumn()
    addFill(rates, to: networkColumn)

    let wattsColumn = makeVStack(spacing: 4)
    addRow(wattsValue, to: wattsColumn)
    addRow(wattsCaption, to: wattsColumn)
    let powerHero = makeHStack(spacing: 0, alignment: .top)
    addRow(wattsColumn, to: powerHero)
    addRow(makeSpacer(), to: powerHero)
    addRow(batteryRing, to: powerHero)
    let powerColumn = makeColumn()
    addFill(powerHero, to: powerColumn)

    return makeTwoColumnRow(networkColumn, powerColumn)
  }

  private func makeChartsRow() -> NSView {
    let networkColumn = makeColumn()
    addFill(networkChart, to: networkColumn)
    let powerColumn = makeColumn()
    addFill(powerChart, to: powerColumn)
    return makeTwoColumnRow(networkColumn, powerColumn)
  }

  private func makeDetailRow() -> NSView {
    let networkColumn = makeColumn()
    addFill(appUsageHeading, to: networkColumn)
    addFill(appUsageRows, to: networkColumn, spacingAfter: 8)
    addFill(cumulativeHeading, to: networkColumn)
    let totals = makeHStack(spacing: 20)
    totals.distribution = .fillEqually
    addRow(receivedCell, to: totals)
    addRow(sentCell, to: totals)
    addFill(totals, to: networkColumn)

    let powerColumn = makeColumn()
    addFill(powerHeading, to: powerColumn, spacingAfter: 6)
    addFill(makePowerCard(), to: powerColumn)

    return makeTwoColumnRow(networkColumn, powerColumn)
  }

  private func makePowerCard() -> NSView {
    let flowCells = makeHStack(spacing: 12)
    flowCells.distribution = .fill
    addRow(dcInCell, to: flowCells)
    addRow(makeDividerColumn(height: 34), to: flowCells)
    addRow(batteryCell, to: flowCells)
    dcInCell.widthAnchor.constraint(equalTo: batteryCell.widthAnchor).isActive = true
    dcInCell.setContentHuggingPriority(.defaultLow, for: .horizontal)
    batteryCell.setContentHuggingPriority(.defaultLow, for: .horizontal)

    let kvStack = makeVStack(spacing: 5)
    addFill(makeKVRow(remainingRow, healthRow), to: kvStack)
    addFill(makeKVRow(voltageRow, cyclesRow), to: kvStack)
    addFill(makeKVRow(currentRow, temperatureRow), to: kvStack)

    let content = makeVStack(spacing: 9)
    addFill(flowCells, to: content)
    addFill(PanelDividerView(), to: content)
    addFill(kvStack, to: content)
    return PanelCardView(content: content)
  }

  private func makeKVRow(_ left: MetricRowView, _ right: MetricRowView) -> NSView {
    let row = makeHStack(spacing: 14)
    row.distribution = .fillEqually
    addRow(left, to: row)
    addRow(right, to: row)
    return row
  }

  private func buildHeatSection() {
    addFill(heatHeading, to: heatSection)
    fanUnavailableLabel.isHidden = true
    addFill(fanUnavailableLabel, to: heatSection)
    addFill(fanGrid, to: heatSection)
  }

  private func buildControlSection() {
    addFill(PanelDividerView(), to: controlSection, spacingAfter: 12)
    addFill(fanControlCard, to: controlSection)
  }

  private func makeColumn() -> NSStackView {
    let column = makeVStack(spacing: 6)
    constrainColumn(column)
    return column
  }

  /// Both columns of the full-width row are pinned to the shared column width.
  private func makeTwoColumnRow(_ left: NSView, _ right: NSView) -> NSView {
    let row = makeHStack(spacing: AppKitPanelLayout.columnGap, alignment: .top)
    addRow(left, to: row)
    addRow(right, to: row)
    constrainColumn(left)
    constrainColumn(right)
    return row
  }

  private func constrainColumn(_ view: NSView) {
    view.widthAnchor.constraint(equalToConstant: AppKitPanelLayout.columnWidth).isActive = true
  }

  // MARK: - Model

  override func applyModel() {
    updateHeaders()
    updateHero()
    networkChart.update(
      points: model.networkHistory.elements, seconds: 60, showsSecondSeries: true,
      bits: model.preferences.bits)
    powerChart.update(
      points: model.powerHistory.elements, seconds: 300, showsSecondSeries: false, bits: false)
    updateDetails()
    updateFanSection(details: model.powerDetails.sample)
    fanControlCard.refresh()
  }

  private var networkAvailable: Bool {
    model.networkError == nil && !model.network.interfaces.isEmpty
  }

  private func updateHeaders() {
    networkHeader.update(
      status: model.networkError != nil
        ? "暂不可用" : (model.network.interfaces.isEmpty ? "未连接" : "已连接"),
      available: networkAvailable)
    networkHeader.update(subtitle: interfaceSummary())

    let powerAvailable = model.power.systemWatts != nil
    powerHeader.update(
      status: powerAvailable ? (model.power.estimated ? "估算" : "实时") : "不可用",
      available: powerAvailable)
    powerHeader.update(subtitle: model.power.source)
  }

  private func updateHero() {
    let down = DisplayFormat.parts(
      DisplayFormat.rate(model.network.download, bits: model.preferences.bits))
    let up = DisplayFormat.parts(
      DisplayFormat.rate(model.network.upload, bits: model.preferences.bits))
    downloadBlock.update(value: networkAvailable ? down.value : "—", unit: down.unit)
    uploadBlock.update(value: networkAvailable ? up.value : "—", unit: up.unit)
    wattsValue.update(
      value: model.power.systemWatts.map { String(format: "%.1f", $0) } ?? "—", unit: "W")
    let battery = model.powerDetails.sample.battery
    batteryRing.update(percent: battery?.percent, state: ringState(for: battery))
  }

  private func updateDetails() {
    let details = model.powerDetails.sample
    let battery = details.battery
    powerHeading.update(detail: powerDetailText(battery))
    dcInCell.update(value: details.dcInWatts.map(DisplayFormat.watts) ?? "—")
    batteryCell.update(
      value: battery?.watts.map { ($0 > 0 ? "+" : "") + DisplayFormat.watts($0) } ?? "—")
    remainingRow.update(
      title: battery?.state == .charging ? "预计充满" : "预计剩余",
      value: battery?.minutesRemaining.map { "\($0 / 60) 小时 \($0 % 60) 分钟" } ?? "—")
    healthRow.update(value: battery?.healthPercent.map { String(format: "%.0f%%", $0) } ?? "—")
    voltageRow.update(value: voltsText(battery))
    cyclesRow.update(value: battery?.cycles.map { "\($0) 次" } ?? "—")
    currentRow.update(value: ampsText(battery))
    temperatureRow.update(
      value: battery?.temperature.map { String(format: "%.1f °C", $0) } ?? "—")
    receivedCell.update(value: networkAvailable ? DisplayFormat.bytes(model.network.received) : "—")
    sentCell.update(value: networkAvailable ? DisplayFormat.bytes(model.network.sent) : "—")
  }

  private func updateFanSection(details: PowerSample) {
    let control = model.fanControl
    let fanCount = model.powerDetails.knownFanCount
    let visible = fanCount != 0 || control.isOn
    if visible != heatSectionVisible {
      heatSectionVisible = visible
      heatSection.isHidden = !visible
      controlSection.isHidden = !visible
      setNeedsContentSizeUpdate()
    }
    heatHeading.update(
      detail: details.temperature.map { String(format: "芯片 %.1f °C", $0) } ?? "芯片 — °C")

    if renderedFanCount != fanCount {
      renderedFanCount = fanCount
      rebuildFanGrid(count: fanCount ?? 0)
      fanUnavailableLabel.isHidden = fanCount != nil
      fanGrid.isHidden = (fanCount ?? 0) == 0
      setNeedsContentSizeUpdate()
    }
    for readout in fanReadouts {
      readout.view.update(fan: details.fans.first { $0.id == readout.id })
    }
  }

  private func rebuildFanGrid(count: Int) {
    for view in fanGrid.arrangedSubviews {
      fanGrid.removeArrangedSubview(view)
      view.removeFromSuperview()
    }
    fanReadouts.removeAll()
    guard count > 0 else { return }
    var index = 0
    while index < count {
      let row = makeHStack(spacing: AppKitPanelLayout.columnGap)
      row.distribution = .fillEqually
      let left = FanReadoutView(id: index)
      fanReadouts.append((index, left))
      addRow(left, to: row)
      if index + 1 < count {
        let right = FanReadoutView(id: index + 1)
        fanReadouts.append((index + 1, right))
        addRow(right, to: row)
      } else {
        // Odd fan count: the spacer keeps the single readout at half width.
        addRow(makeSpacer(), to: row)
      }
      addFill(row, to: fanGrid, spacingAfter: 12)
      index += 2
    }
  }

  // MARK: - App usage

  private func configureAppUsageCallbacks() {
    appUsageHeading.toolTip =
      "按进程统计最近 2 秒的下载与上传；经代理或 VPN 的流量可能记在代理进程下"
    appUsageModel.onUpdate = { [weak self] in
      guard let self else { return }
      self.appUsageRows.update(
        rows: self.appUsageModel.rows, bits: self.model.preferences.bits)
    }
    appUsageModel.onStateChange = { [weak self] state in
      guard let self else { return }
      switch state {
      case .loading: self.appUsageHeading.update(detail: "采样中…")
      case .ready: self.appUsageHeading.update(detail: "前三 · 2 秒")
      case .unavailable: self.appUsageHeading.update(detail: "暂不可用")
      }
    }
  }

  // MARK: - Formatting helpers

  private func interfaceSummary() -> String {
    if model.networkError != nil { return "数据暂不可用" }
    let interfaces = model.network.interfaces
    guard !interfaces.isEmpty else {
      return model.preferences.interface.isEmpty ? "自动选择" : model.preferences.interface
    }
    let names = interfaces.map { model.interfaceNames[$0.name] ?? $0.name }
    if names.count == 1 { return "\(names[0]) · \(interfaces[0].name)" }
    return "\(names[0]) 等 \(names.count) 个接口"
  }

  private func powerDetailText(_ battery: BatterySample?) -> String {
    guard let battery else { return "不可用" }
    var text = battery.state.rawValue
    if battery.externalConnected, let watts = battery.adapterWatts {
      text += " · 适配器 \(Int(watts)) W"
    }
    return text
  }

  private func ringState(for battery: BatterySample?) -> BatteryRingState {
    guard let battery, let percent = battery.percent else { return .normal }
    if percent < 20 { return .low }
    if battery.state == .charging { return .charging }
    return .normal
  }

  private func voltsText(_ battery: BatterySample?) -> String {
    battery?.volts.map { String(format: "%.2f V", $0) } ?? "—"
  }

  private func ampsText(_ battery: BatterySample?) -> String {
    battery?.amps.map { String(format: "%+.2f A", $0) } ?? "—"
  }
}
