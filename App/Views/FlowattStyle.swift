import SwiftUI

enum FlowattStyle {
  static let energy = Color.teal
  static let download = Color.teal
  static let upload = Color.orange

  static func text(_ size: CGFloat = 12, medium: Bool = false) -> Font {
    .custom(medium ? "PingFangSC-Medium" : "PingFangSC-Regular", size: size)
  }
  static func number(_ size: CGFloat, strong: Bool = false) -> Font {
    .custom(strong ? "AvenirNextCondensed-DemiBold" : "AvenirNextCondensed-Medium", size: size)
      .monospacedDigit()
  }
  static func caption(_ size: CGFloat = 10) -> Font {
    .custom("AvenirNext-Medium", size: size)
  }
}

struct SectionHeading: View {
  let title: String
  let symbol: String
  var detail: String? = nil

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: symbol).font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary).accessibilityHidden(true)
      Text(title).font(FlowattStyle.text(12, medium: true))
      Spacer()
      if let detail {
        Text(detail).font(FlowattStyle.text(10)).foregroundStyle(.secondary)
      }
    }
  }
}

struct StatusBadge: View {
  let text: String
  var color: Color = .secondary

  var body: some View {
    HStack(spacing: 5) {
      Circle().fill(color).frame(width: 5, height: 5).accessibilityHidden(true)
      Text(text).font(FlowattStyle.text(10, medium: true))
    }
    .padding(.horizontal, 9).padding(.vertical, 5)
    .background(color.opacity(0.09), in: Capsule())
    .accessibilityElement(children: .combine)
  }
}

struct InstrumentHeader: View {
  let title: String
  let subtitle: String
  let symbol: String
  let color: Color
  let status: String
  var available = true

  var body: some View {
    HStack(spacing: 9) {
      Image(systemName: symbol).font(.system(size: 14, weight: .medium))
        .foregroundStyle(color).frame(width: 32, height: 32)
        .background(color.opacity(0.1), in: .rect(cornerRadius: 10))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 0) {
        Text(title).font(FlowattStyle.text(14, medium: true))
        Text(subtitle).font(FlowattStyle.caption(8)).tracking(1.8).foregroundStyle(.secondary)
      }
      Spacer()
      StatusBadge(text: status, color: available ? color : .secondary)
    }
  }
}

struct InstrumentValue: View {
  let value: String
  let unit: String
  var size: CGFloat = 46

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 5) {
      Text(value).font(FlowattStyle.number(size, strong: true)).tracking(-0.8)
        .contentTransition(.numericText())
      Text(unit).font(FlowattStyle.caption(size > 40 ? 16 : 12)).foregroundStyle(.secondary)
    }
    .lineLimit(1).minimumScaleFactor(0.7)
    .accessibilityElement(children: .combine)
  }
}

struct InstrumentCell: View {
  let title: String
  let value: String
  var symbol: String? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 4) {
        if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
        Text(title)
      }.font(FlowattStyle.text(10)).foregroundStyle(.secondary)
      Text(value).font(FlowattStyle.number(21, strong: true)).lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

struct InsetSurface<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    content().padding(10).frame(maxWidth: .infinity, alignment: .leading)
      .background(.primary.opacity(0.035), in: .rect(cornerRadius: 14))
      .overlay {
        RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.045), lineWidth: 0.5)
          .allowsHitTesting(false)
      }
  }
}

struct QuietButtonStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    ButtonSurface(configuration: configuration, reduceMotion: reduceMotion)
  }

  private struct ButtonSurface: View {
    let configuration: ButtonStyle.Configuration
    let reduceMotion: Bool
    @State private var hovering = false

    var body: some View {
      configuration.label
        .foregroundStyle(hovering ? .primary : .secondary)
        .padding(.vertical, 6).padding(.horizontal, 8)
        .background(
          .primary.opacity(configuration.isPressed ? 0.12 : (hovering ? 0.06 : 0)),
          in: .rect(cornerRadius: 8)
        )
        .contentShape(.rect(cornerRadius: 8))
        .onHover { hovering = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovering)
    }
  }
}
