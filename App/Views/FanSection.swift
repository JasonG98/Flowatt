import FlowattCore
import SwiftUI

struct FanSection: View {
  let model: AppModel
  private var sample: PowerSample { model.powerDetails.sample }

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      SectionHeading(
        title: "散热", symbol: "fan",
        detail: sample.temperature.map { String(format: "芯片 %.1f °C", $0) } ?? "芯片 — °C")
      if let count = model.powerDetails.knownFanCount, count > 0 {
        LazyVGrid(
          columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible())], spacing: 12
        ) {
          ForEach(0..<count, id: \.self) { id in
            FanReadout(id: id, fan: sample.fans.first { $0.id == id })
          }
        }
      } else if model.powerDetails.knownFanCount == nil {
        Text("转速不可用").font(FlowattStyle.text(11)).foregroundStyle(.secondary)
      }
      // Keep recovery and cancellation reachable even if sensor reads fail.
      InsetSurface { FanControlView(model: model) }
    }
  }
}

private struct FanReadout: View {
  let id: Int
  let fan: FanSample?
  private var current: String { fan.map { String(Int($0.current)) } ?? "—" }
  private var minimum: String { fan.map { String(Int($0.minimum)) } ?? "—" }
  private var maximum: String { fan.map { String(Int($0.maximum)) } ?? "—" }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text("风扇 \(id + 1)").font(FlowattStyle.text(10)).foregroundStyle(.secondary)
        Spacer()
        if fan?.current == 0 {
          Text("已停转").font(FlowattStyle.text(9)).foregroundStyle(.secondary)
        }
      }
      InstrumentValue(value: current, unit: "RPM", size: 28)
      Canvas { context, size in
        let count = 24
        let fraction = fan.map { min(1, max(0, $0.current / max(1, $0.maximum))) } ?? 0
        let gap: CGFloat = 2
        let width = (size.width - CGFloat(count - 1) * gap) / CGFloat(count)
        for index in 0..<count {
          let rect = CGRect(
            x: CGFloat(index) * (width + gap), y: 0, width: width, height: size.height)
          let color =
            Double(index) / Double(count) < fraction
            ? FlowattStyle.energy.opacity(0.7) : Color.primary.opacity(0.08)
          context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
        }
      }.frame(height: 7).accessibilityHidden(true)
      HStack {
        Text("标称最低 \(minimum)")
        Spacer(minLength: 2)
        Text("最高 \(maximum)")
      }.font(FlowattStyle.text(9)).foregroundStyle(.secondary)
    }
    .help(
      "当前 \(current) RPM；标称最低 \(minimum) RPM；最高 \(maximum) RPM。系统自动模式可低于标称最低值或停转。"
    )
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("风扇 \(id + 1)")
    .accessibilityValue(
      "当前 \(current) RPM，标称最低 \(minimum)，最高 \(maximum) RPM")
  }
}
