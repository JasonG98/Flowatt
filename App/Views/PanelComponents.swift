import SwiftUI

enum PanelMetrics {
  static let cornerRadius: CGFloat = 24
  static let width: CGFloat = 380
}

struct PanelSurface<Content: View>: View {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast
  @ViewBuilder let content: () -> Content

  var body: some View {
    if reduceTransparency || contrast == .increased {
      content().background(
        Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: PanelMetrics.cornerRadius))
    } else {
      content().glassEffect(.regular, in: .rect(cornerRadius: PanelMetrics.cornerRadius))
    }
  }
}

struct MetricRow: View {
  let title: String
  let value: String

  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(title).foregroundStyle(.secondary)
      Spacer(minLength: 12)
      Text(value).monospacedDigit().multilineTextAlignment(.trailing)
    }
    .font(FlowattStyle.text(11))
    .accessibilityElement(children: .combine)
  }
}

struct PanelFooter: View {
  let settings: () -> Void
  let about: () -> Void
  let quit: () -> Void

  var body: some View {
    VStack(spacing: 9) {
      Divider()
      HStack(spacing: 4) {
        actionButton("设置", symbol: "slider.horizontal.3", action: settings)
          .keyboardShortcut(",").help("设置 · ⌘,")
        Spacer(minLength: 8)
        actionButton("关于", symbol: "info.circle", action: about)
        Spacer(minLength: 8)
        actionButton("退出", symbol: "power", action: quit)
          .keyboardShortcut("q").help("退出 Flowatt · ⌘Q")
      }
    }
  }

  private func actionButton(_ text: String, symbol: String, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Label(text, systemImage: symbol).font(FlowattStyle.text(11))
    }.buttonStyle(QuietButtonStyle())
  }
}
