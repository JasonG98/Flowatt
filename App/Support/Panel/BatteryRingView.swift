import AppKit
import FlowattCore

// MARK: - Battery ring

enum PanelBatteryRing {
  static func fraction(percent: Double?) -> Double {
    guard let percent, percent.isFinite else { return 0 }
    return min(1, max(0, percent / 100))
  }
}

enum BatteryRingState {
  case normal
  case charging
  case low
}

final class BatteryRingView: AppearanceAwareView {
  private let valueLabel = makeLabel("—", font: PanelPalette.number(17, strong: true))
  private let captionLabel = makeLabel(
    "电量", font: PanelPalette.text(9), color: .secondaryLabelColor)
  private var percent: Double?
  private var state: BatteryRingState = .normal
  private static let ringSize: CGFloat = 52
  private static let ringWidth: CGFloat = 4

  init() {
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    addSubview(valueLabel)
    addSubview(captionLabel)
    valueLabel.translatesAutoresizingMaskIntoConstraints = false
    captionLabel.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: Self.ringSize),
      heightAnchor.constraint(equalToConstant: Self.ringSize + 4 + 11),
      valueLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
      valueLabel.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.ringSize / 2),
      captionLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
      captionLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("电池电量")
    update(percent: nil)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(percent: Double?, state: BatteryRingState = .normal) {
    self.percent = percent
    self.state = state
    valueLabel.stringValue = percent.map { String(Int($0)) } ?? "—"
    setAccessibilityValue(percent == nil ? "不可用" : "\(valueLabel.stringValue)%")
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let ringRect = NSRect(
      x: 0, y: bounds.height - Self.ringSize, width: Self.ringSize, height: Self.ringSize)
    let center = NSPoint(x: ringRect.midX, y: ringRect.midY)
    let radius = (Self.ringSize - Self.ringWidth) / 2

    NSColor.labelColor.withAlphaComponent(0.08).setStroke()
    let track = NSBezierPath()
    track.lineWidth = Self.ringWidth
    track.appendArc(
      withCenter: center, radius: radius, startAngle: 0, endAngle: 360, clockwise: false)
    track.stroke()

    if let percent {
      let fraction = CGFloat(PanelBatteryRing.fraction(percent: percent))
      let arc = NSBezierPath()
      arc.lineWidth = Self.ringWidth
      arc.lineCapStyle = .round
      arc.appendArc(
        withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * fraction,
        clockwise: true)
      ringColor.setStroke()
      arc.stroke()
    }
  }

  private var ringColor: NSColor {
    switch state {
    case .charging: return PanelPalette.stateOK
    case .low: return PanelPalette.stateCritical
    case .normal: return PanelPalette.energy
    }
  }
}
