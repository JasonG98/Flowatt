import FlowattCore
import SwiftUI

struct PowerPanel: View {
  let model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      InstrumentHeader(
        title: "功率", subtitle: "FLOWATT / ENERGY", symbol: "bolt.fill",
        color: FlowattStyle.energy,
        status: model.power.systemWatts == nil ? "不可用" : (model.power.estimated ? "估算" : "实时"),
        available: model.power.systemWatts != nil
      )
      .help(model.power.source)
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 0) {
          InstrumentValue(
            value: model.power.systemWatts.map { String(format: "%.1f", $0) } ?? "—", unit: "W",
            size: 48)
          Text("整机功耗").font(FlowattStyle.text(10)).foregroundStyle(.secondary)
        }
        Spacer()
        BatteryGauge(percent: model.powerDetails.sample.battery?.percent)
      }
      HistoryChart(points: model.powerHistory.elements, seconds: 300, power: true)
      Divider()
      PowerDetails(sample: model.powerDetails.sample)
      if model.powerDetails.knownFanCount != 0 || model.fanControl.isOn {
        Divider()
        FanSection(model: model)
      }
    }
  }
}

private struct BatteryGauge: View {
  let percent: Double?
  private var value: String { percent.map { String(Int($0)) } ?? "—" }

  var body: some View {
    VStack(spacing: 4) {
      ZStack {
        Circle().stroke(.primary.opacity(0.07), lineWidth: 3)
        Circle().trim(from: 0, to: min(1, max(0, (percent ?? 0) / 100)))
          .stroke(FlowattStyle.energy, style: StrokeStyle(lineWidth: 3, lineCap: .round))
          .rotationEffect(.degrees(-90))
        Text(value).font(FlowattStyle.number(21, strong: true))
      }.frame(width: 44, height: 44)
      Text("电量 %").font(FlowattStyle.text(9)).foregroundStyle(.secondary)
    }
    .padding(.trailing, 3)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("电池电量").accessibilityValue(percent == nil ? "不可用" : "\(value)%")
  }
}

private struct PowerDetails: View {
  let sample: PowerSample
  private var battery: BatterySample? { sample.battery }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      SectionHeading(title: "电源", symbol: "powerplug", detail: battery?.state.rawValue ?? "不可用")
      InsetSurface {
        HStack(spacing: 16) {
          InstrumentCell(
            title: "DC IN", value: sample.dcInWatts.map(DisplayFormat.watts) ?? "—",
            symbol: "powerplug")
          Divider().frame(height: 30)
          InstrumentCell(
            title: "电池功率",
            value: battery?.watts.map { ($0 > 0 ? "+" : "") + DisplayFormat.watts($0) } ?? "—",
            symbol: "battery.100percent")
        }
      }
      // Sensor availability changes values, never the row layout.
      VStack(spacing: 7) {
        MetricRow(
          title: battery?.state == .charging ? "预计充满" : "预计剩余",
          value: battery?.minutesRemaining.map { "\($0 / 60) 小时 \($0 % 60) 分钟" } ?? "—")
        MetricRow(title: "适配器", value: adapter)
        MetricRow(title: "电压 / 电流", value: voltageAndCurrent)
        HStack(spacing: 16) {
          MetricRow(
            title: "健康度", value: battery?.healthPercent.map { String(format: "%.0f%%", $0) } ?? "—")
          Divider().frame(height: 12)
          MetricRow(title: "循环", value: battery?.cycles.map { "\($0) 次" } ?? "—")
        }
        MetricRow(
          title: "电池温度", value: battery?.temperature.map { String(format: "%.1f °C", $0) } ?? "—")
      }
    }
    .help("— 表示当前读数不可用")
  }

  private var adapter: String {
    guard let battery else { return "—" }
    return battery.externalConnected
      ? battery.adapterWatts.map { "已连接 · \(Int($0)) W" } ?? "已连接" : "未连接"
  }

  private var voltageAndCurrent: String {
    guard let volts = battery?.volts, let amps = battery?.amps else { return "—" }
    return String(format: "%.2f V / %+.2f A", volts, amps)
  }
}
