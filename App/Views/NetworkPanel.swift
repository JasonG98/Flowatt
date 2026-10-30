import FlowattCore
import SwiftUI

struct NetworkPanel: View {
  let model: AppModel

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      InstrumentHeader(
        title: "网络", subtitle: "FLOWATT / NETWORK", symbol: "arrow.up.arrow.down",
        color: FlowattStyle.download, status: status,
        available: model.networkError == nil
          && !model.network.interfaces.isEmpty)
      HStack(spacing: 20) {
        rate(
          "下载", symbol: "arrow.down", value: model.network.download, color: FlowattStyle.download)
        Divider().frame(height: 44)
        rate("上传", symbol: "arrow.up", value: model.network.upload, color: FlowattStyle.upload)
      }
      if let error = model.networkError {
        Text(error).font(FlowattStyle.text(11)).foregroundStyle(.secondary)
      }
      HistoryChart(
        points: model.networkHistory.elements, seconds: 60, secondSeries: true,
        bits: model.preferences.bits)
      Divider()
      VStack(spacing: 12) {
        SectionHeading(
          title: "网络接口", symbol: "network",
          detail: model.preferences.interface.isEmpty ? "自动选择" : model.preferences.interface)
        if model.network.interfaces.isEmpty {
          Text("当前没有已连接的统计接口").font(FlowattStyle.text(11)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        ForEach(model.network.interfaces) { interface in
          InsetSurface {
            HStack(spacing: 10) {
              Image(systemName: "network")
                .font(.system(size: 18)).foregroundStyle(.secondary)
                .frame(width: 28).accessibilityHidden(true)
              VStack(alignment: .leading, spacing: 3) {
                Text(model.interfaceNames[interface.name] ?? interface.name)
                  .font(FlowattStyle.text(12, medium: true))
                Text(interface.name).font(FlowattStyle.caption(10)).foregroundStyle(.secondary)
              }
              Spacer(minLength: 6)
              VStack(alignment: .trailing, spacing: 3) {
                Label(
                  DisplayFormat.rate(interface.download, bits: model.preferences.bits),
                  systemImage: "arrow.down"
                ).foregroundStyle(FlowattStyle.download)
                Label(
                  DisplayFormat.rate(interface.upload, bits: model.preferences.bits),
                  systemImage: "arrow.up"
                ).foregroundStyle(FlowattStyle.upload)
              }.font(FlowattStyle.caption(10)).monospacedDigit()
            }.accessibilityElement(children: .combine)
          }
        }
      }
      VStack(alignment: .leading, spacing: 12) {
        SectionHeading(title: "累计流量", symbol: "chart.bar.xaxis", detail: "自开机或接口重置")
        HStack(spacing: 20) {
          InstrumentCell(title: "已下载", value: DisplayFormat.bytes(model.network.received))
          InstrumentCell(title: "已上传", value: DisplayFormat.bytes(model.network.sent))
        }
      }
    }
  }

  private var status: String {
    if model.networkError != nil { return "暂不可用" }
    return model.network.interfaces.isEmpty ? "未连接" : "已连接"
  }

  private func rate(_ title: String, symbol: String, value: Double, color: Color) -> some View {
    let formatted = DisplayFormat.rate(value, bits: model.preferences.bits)
    let parts = formatted.split(separator: " ", maxSplits: 1).map(String.init)
    return VStack(alignment: .leading, spacing: 4) {
      Label(title, systemImage: symbol).font(FlowattStyle.text(11, medium: true)).foregroundStyle(
        color)
      InstrumentValue(
        value: model.networkError == nil ? parts.first ?? "—" : "—",
        unit: parts.count > 1 ? parts[1] : "", size: 36)
    }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
  }
}
