import AppKit
import FlowattCore

final class PowerPanelViewController: PanelContentViewController {
  private let header = PanelHeaderView(
    title: "功率", subtitle: "FLOWATT / ENERGY", symbol: "bolt.fill",
    accent: PanelPalette.energy)
  private let wattsValue = BigInstrumentValueView(value: "—", unit: "W", size: 48)
  private let wattsCaption = makeLabel(
    "整机功耗", font: PanelPalette.text(10), color: .secondaryLabelColor)
  private let batteryRing = BatteryRingView()
  private let chart = HistoryChartView(power: true)
  private let powerHeading = SectionHeadingView(title: "电源", symbol: "powerplug")
  private let dcInCell = InstrumentCellView(title: "DC IN", symbol: "powerplug")
  private let batteryCell = InstrumentCellView(title: "电池功率", symbol: "battery.100percent")
  private let remainingRow = MetricRowView(title: "预计剩余")
  private let adapterRow = MetricRowView(title: "适配器")
  private let voltageRow = MetricRowView(title: "电压 / 电流")
  private let healthRow = MetricRowView(title: "健康度")
  private let cyclesRow = MetricRowView(title: "循环")
  private let temperatureRow = MetricRowView(title: "电池温度")
  private let heatHeading = SectionHeadingView(title: "散热", symbol: "fan")
  private let fanStack = makeVStack(spacing: 12)
  private let fanUnavailableLabel = makeLabel(
    "转速不可用", font: PanelPalette.text(11), color: .secondaryLabelColor)
  private lazy var fanControlCard = FanControlCardView(model: model)
  private let heatDivider = PanelDividerView()
  private let heatSection = makeVStack(spacing: 9)
  private var fanReadouts: [(id: Int, view: FanReadoutView)] = []
  private var renderedFanCount: Int? = -1
  private var heatSectionVisible = true

  override func buildContent() -> NSView {
    // 12 pt is the SwiftUI panel's section spacing; +2 pt per gap compensates for AppKit's
    // slightly shorter text/padding metrics so the panel keeps the previous height (734 pt).
    let content = makeVStack(spacing: 14)
    addFill(header, to: content)

    let wattsRow = makeHStack(spacing: 0)
    let wattsColumn = makeVStack(spacing: 0)
    addRow(wattsValue, to: wattsColumn)
    addRow(wattsCaption, to: wattsColumn)
    addRow(wattsColumn, to: wattsRow)
    addRow(makeSpacer(), to: wattsRow)
    addRow(batteryRing, to: wattsRow)
    batteryRing.setContentHuggingPriority(.required, for: .horizontal)
    addFill(wattsRow, to: content)

    addFill(chart, to: content)
    addFill(PanelDividerView(), to: content)

    // +1 pt over the SwiftUI 9 pt spacing for the same height-parity reason as above.
    let details = makeVStack(spacing: 10)
    addFill(powerHeading, to: details)
    let cells = makeHStack(spacing: 16)
    addRow(dcInCell, to: cells)
    let cellsDivider = makeDividerColumn(height: 30)
    addRow(cellsDivider, to: cells)
    addRow(batteryCell, to: cells)
    addFill(InsetCardView(content: cells), to: details)

    let metrics = makeVStack(spacing: 7)
    addFill(remainingRow, to: metrics)
    addFill(adapterRow, to: metrics)
    addFill(voltageRow, to: metrics)
    let healthCycleRow = makeHStack(spacing: 16)
    addRow(healthRow, to: healthCycleRow)
    addRow(makeDividerColumn(height: 12), to: healthCycleRow)
    addRow(cyclesRow, to: healthCycleRow)
    healthRow.widthAnchor.constraint(equalTo: cyclesRow.widthAnchor).isActive = true
    addFill(healthCycleRow, to: metrics)
    addFill(temperatureRow, to: metrics)
    addFill(metrics, to: details)
    addFill(details, to: content)

    heatDivider.isHidden = true
    addFill(heatDivider, to: content)
    addFill(heatHeading, to: heatSection)
    fanUnavailableLabel.isHidden = true
    addFill(fanUnavailableLabel, to: heatSection)
    addFill(fanStack, to: heatSection)
    addFill(fanControlCard, to: heatSection)
    addFill(heatSection, to: content)

    let outer = makeVStack(spacing: 12)
    addFill(content, to: outer)
    addFill(PanelFooterBar(actions: actions), to: outer)
    return outer
  }

  private func makeDividerColumn(height: CGFloat) -> NSView {
    let column = makeVStack(spacing: 0)
    let divider = PanelDividerView()
    divider.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      divider.widthAnchor.constraint(equalToConstant: 1),
      divider.heightAnchor.constraint(equalToConstant: height),
    ])
    addRow(divider, to: column)
    return column
  }

  override func applyModel() {
    let power = model.power
    let details = model.powerDetails.sample
    let battery = details.battery

    header.update(
      status: power.systemWatts == nil ? "不可用" : (power.estimated ? "估算" : "实时"),
      available: power.systemWatts != nil)
    header.toolTip = power.source

    wattsValue.update(
      value: power.systemWatts.map { String(format: "%.1f", $0) } ?? "—", unit: "W")
    batteryRing.update(percent: battery?.percent)
    chart.update(
      points: model.powerHistory.elements, seconds: 300, showsSecondSeries: false, bits: false)

    powerHeading.update(title: nil, detail: battery?.state.rawValue ?? "不可用")
    dcInCell.update(title: nil, value: details.dcInWatts.map(DisplayFormat.watts) ?? "—")
    batteryCell.update(
      title: nil,
      value: battery?.watts.map { ($0 > 0 ? "+" : "") + DisplayFormat.watts($0) } ?? "—")

    remainingRow.update(
      title: battery?.state == .charging ? "预计充满" : "预计剩余",
      value: battery?.minutesRemaining.map { "\($0 / 60) 小时 \($0 % 60) 分钟" } ?? "—")
    adapterRow.update(title: nil, value: adapterText(battery))
    voltageRow.update(title: nil, value: voltageAndCurrent(battery))
    healthRow.update(
      title: nil, value: battery?.healthPercent.map { String(format: "%.0f%%", $0) } ?? "—")
    cyclesRow.update(title: nil, value: battery?.cycles.map { "\($0) 次" } ?? "—")
    temperatureRow.update(
      title: nil, value: battery?.temperature.map { String(format: "%.1f °C", $0) } ?? "—")

    updateFanSection(details: details)
    fanControlCard.refresh()
  }

  private func updateFanSection(details: PowerSample) {
    let control = model.fanControl
    let fanCount = model.powerDetails.knownFanCount
    let visible = fanCount != 0 || control.isOn
    if visible != heatSectionVisible {
      heatSectionVisible = visible
      heatDivider.isHidden = !visible
      heatSection.isHidden = !visible
      setNeedsContentSizeUpdate()
    }
    heatHeading.update(
      title: nil,
      detail: details.temperature.map { String(format: "芯片 %.1f °C", $0) } ?? "芯片 — °C")

    if renderedFanCount != fanCount {
      renderedFanCount = fanCount
      rebuildFanGrid(count: fanCount ?? 0)
      fanUnavailableLabel.isHidden = fanCount != nil
      fanStack.isHidden = (fanCount ?? 0) == 0
      setNeedsContentSizeUpdate()
    }
    for readout in fanReadouts {
      readout.view.update(fan: details.fans.first { $0.id == readout.id })
    }
  }

  private func rebuildFanGrid(count: Int) {
    for view in fanStack.arrangedSubviews {
      fanStack.removeArrangedSubview(view)
      view.removeFromSuperview()
    }
    fanReadouts.removeAll()
    guard count > 0 else { return }
    var index = 0
    while index < count {
      let row = makeHStack(spacing: 20)
      let left = FanReadoutView(id: index)
      fanReadouts.append((index, left))
      addRow(left, to: row)
      if index + 1 < count {
        let right = FanReadoutView(id: index + 1)
        fanReadouts.append((index + 1, right))
        addRow(right, to: row)
        left.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true
      } else {
        let placeholder = NSView()
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        addRow(placeholder, to: row)
        placeholder.widthAnchor.constraint(equalTo: left.widthAnchor).isActive = true
      }
      addFill(row, to: fanStack, spacingAfter: 12)
      index += 2
    }
  }

  private func adapterText(_ battery: BatterySample?) -> String {
    guard let battery else { return "—" }
    return battery.externalConnected
      ? battery.adapterWatts.map { "已连接 · \(Int($0)) W" } ?? "已连接" : "未连接"
  }

  private func voltageAndCurrent(_ battery: BatterySample?) -> String {
    guard let volts = battery?.volts, let amps = battery?.amps else { return "—" }
    return String(format: "%.2f V / %+.2f A", volts, amps)
  }
}
