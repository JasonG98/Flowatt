import FlowattCore
import SwiftUI

struct HistoryChart: View {
  let points: [HistoryPoint]
  let seconds: Double
  var secondSeries = false
  var bits = false
  var power = false

  var body: some View {
    let recent = points.filter { $0.date >= Date.now.addingTimeInterval(-seconds) }
    let end = recent.last?.date ?? .now
    let peak = recent.map { max($0.first, secondSeries ? $0.second : 0) }.max() ?? 0
    let scale = max(peak, power ? 1 : 100)
    VStack(spacing: 8) {
      HStack(spacing: 10) {
        Text(power ? "功率趋势" : "传输趋势").font(FlowattStyle.text(10, medium: true))
        if secondSeries {
          legend("下载", color: FlowattStyle.download, dashed: false)
          legend("上传", color: FlowattStyle.upload, dashed: true)
        }
        Spacer(minLength: 2)
        Text("峰值 \(power ? DisplayFormat.watts(peak) : DisplayFormat.rate(peak, bits: bits))")
          .font(FlowattStyle.text(9)).foregroundStyle(.secondary)
      }
      Canvas { context, size in
        for fraction in [0.0, 0.5, 1.0] {
          var grid = Path()
          grid.move(to: CGPoint(x: 0, y: fraction * size.height))
          grid.addLine(to: CGPoint(x: size.width, y: fraction * size.height))
          context.stroke(
            grid, with: .color(.secondary.opacity(0.16)),
            style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
        }
        for series in 0..<(secondSeries ? 2 : 1) {
          let color = series == 0 ? FlowattStyle.download : FlowattStyle.upload
          let coordinates = recent.map { point in
            CGPoint(
              x: min(
                size.width,
                max(0, (point.date.timeIntervalSince(end) + seconds) / seconds * size.width)),
              y: size.height - 2 - min(1, max(0, series == 0 ? point.first : point.second) / scale)
                * (size.height - 6))
          }
          guard let first = coordinates.first, let last = coordinates.last else { continue }
          var line = Path()
          line.addLines(coordinates)
          if series == 0 && coordinates.count > 1 {
            var area = line
            area.addLine(to: CGPoint(x: last.x, y: size.height))
            area.addLine(to: CGPoint(x: first.x, y: size.height))
            area.closeSubpath()
            context.fill(
              area,
              with: .linearGradient(
                Gradient(colors: [color.opacity(0.2), color.opacity(0.015)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
          }
          context.stroke(
            line, with: .color(color),
            style: StrokeStyle(
              lineWidth: 1.6, lineCap: .round, lineJoin: .round,
              dash: series == 0 ? [] : [3, 3]))
          context.fill(
            Path(ellipseIn: CGRect(x: last.x - 2, y: last.y - 2, width: 4, height: 4)),
            with: .color(color))
        }
      }.frame(height: power ? 48 : 56)
      HStack {
        Text(power ? "5 分钟前" : "60 秒前")
        Spacer()
        Text("现在")
      }.font(FlowattStyle.text(9)).foregroundStyle(.secondary)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(power ? "最近五分钟功率曲线" : "最近六十秒网速曲线，实线为下载，虚线为上传")
    .accessibilityValue(
      "峰值 \(power ? DisplayFormat.watts(peak) : DisplayFormat.rate(peak, bits: bits))")
  }

  private func legend(_ title: String, color: Color, dashed: Bool) -> some View {
    HStack(spacing: 3) {
      HStack(spacing: 2) {
        Capsule().frame(width: dashed ? 4 : 10, height: 2)
        if dashed { Capsule().frame(width: 4, height: 2) }
      }.foregroundStyle(color)
      Text(title).font(FlowattStyle.text(9)).foregroundStyle(.secondary)
    }
  }
}
