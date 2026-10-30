import AppKit
import FlowattCore

// MARK: - Network panel

final class NetworkInterfaceRowView: NSView {
  private let displayNameLabel: NSTextField
  private let interfaceNameLabel: NSTextField
  private let downloadLabel = makeLabel(
    "", font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
    color: PanelPalette.download)
  private let uploadLabel = makeLabel(
    "", font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
    color: PanelPalette.upload)
  private let downloadIcon = makeSymbolView(
    "arrow.down", pointSize: 8, color: PanelPalette.download)
  private let uploadIcon = makeSymbolView("arrow.up", pointSize: 8, color: PanelPalette.upload)
  private let name: String

  init(name: String, displayName: String, bits: Bool = false) {
    self.name = name
    displayNameLabel = makeLabel(displayName, font: PanelPalette.text(12, medium: true))
    interfaceNameLabel = makeLabel(
      name, font: PanelPalette.caption(10), color: .secondaryLabelColor)
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    wantsLayer = true
    layer?.cornerRadius = 14
    layer?.cornerCurve = .continuous
    layer?.borderWidth = 0.5
    performWithResolvedColors {
      layer?.backgroundColor = PanelPalette.cardBackground.cgColor
      layer?.borderColor = PanelPalette.cardBorder.cgColor
    }

    let icon = makeSymbolView("network", pointSize: 18, color: .secondaryLabelColor)
    NSLayoutConstraint.activate([
      icon.widthAnchor.constraint(equalToConstant: 24),
      icon.heightAnchor.constraint(equalToConstant: 20),
    ])
    let names = makeVStack(spacing: 3)
    addRow(displayNameLabel, to: names)
    addRow(interfaceNameLabel, to: names)

    let downloads = makeHStack(spacing: 4)
    addRow(downloadIcon, to: downloads)
    addRow(downloadLabel, to: downloads)
    let uploads = makeHStack(spacing: 4)
    addRow(uploadIcon, to: uploads)
    addRow(uploadLabel, to: uploads)
    let values = makeVStack(spacing: 3)
    downloads.alignment = .trailing
    uploads.alignment = .trailing
    addRow(downloads, to: values)
    addRow(uploads, to: values)
    values.alignment = .trailing

    let row = makeHStack(spacing: 10)
    addRow(icon, to: row)
    addRow(names, to: row)
    addRow(makeSpacer(), to: row)
    addRow(values, to: row)
    addSubview(row)
    pinEdges(row, to: self, insets: NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10))
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    update(displayName: displayName, interface: nil, bits: bits)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(displayName: String, interface rate: InterfaceRate?, bits: Bool) {
    displayNameLabel.stringValue = displayName
    let download = rate.map { DisplayFormat.rate($0.download, bits: bits) } ?? "—"
    let upload = rate.map { DisplayFormat.rate($0.upload, bits: bits) } ?? "—"
    downloadLabel.stringValue = download
    uploadLabel.stringValue = upload
    setAccessibilityLabel("\(displayName)，\(interfaceNameLabel.stringValue)")
    setAccessibilityValue("下载 \(download)，上传 \(upload)")
  }
}

final class NetworkPanelViewController: PanelContentViewController {
  private let header = PanelHeaderView(
    title: "网络", subtitle: "FLOWATT / NETWORK", symbol: "arrow.up.arrow.down",
    accent: PanelPalette.download)
  private let downloadBlock = RateBlockView(
    title: "下载", symbol: "arrow.down", color: PanelPalette.download)
  private let uploadBlock = RateBlockView(
    title: "上传", symbol: "arrow.up", color: PanelPalette.upload)
  private let errorLabel = makeLabel(
    "", font: PanelPalette.text(11), color: .secondaryLabelColor)
  private let chart = HistoryChartView(power: false)
  private let interfaceHeading = SectionHeadingView(title: "网络接口", symbol: "network")
  private let interfaceStack = makeVStack(spacing: 12)
  private let emptyInterfaceLabel = makeLabel(
    "当前没有已连接的统计接口", font: PanelPalette.text(11), color: .secondaryLabelColor)
  private let cumulativeHeading = SectionHeadingView(
    title: "累计流量", symbol: "chart.bar.xaxis", detail: "自开机或接口重置")
  private let receivedCell = InstrumentCellView(title: "已下载")
  private let sentCell = InstrumentCellView(title: "已上传")
  private var interfaceRows: [String: NetworkInterfaceRowView] = [:]
  private var orderedInterfaceNames: [String] = []
  private var errorRowVisible = false
  private var emptyRowVisible = false

  override func buildContent() -> NSView {
    // 18 pt is the SwiftUI panel's section spacing; +1 pt per gap keeps the rendered panel
    // height within 1 pt of the previous SwiftUI panel (535 pt measured in the migration report).
    let content = makeVStack(spacing: 19)
    addFill(header, to: content, spacingAfter: 18)

    let rateRow = makeHStack(spacing: 20)
    addRow(downloadBlock, to: rateRow)
    let divider = makeDividerColumn()
    addRow(divider, to: rateRow)
    addRow(uploadBlock, to: rateRow)
    downloadBlock.widthAnchor.constraint(equalTo: uploadBlock.widthAnchor).isActive = true
    addFill(rateRow, to: content)

    errorLabel.isHidden = true
    errorRowVisible = false
    addFill(errorLabel, to: content)
    addFill(chart, to: content)

    let interfaces = makeVStack(spacing: 12)
    addFill(interfaceHeading, to: interfaces)
    emptyInterfaceLabel.isHidden = true
    addFill(emptyInterfaceLabel, to: interfaces)
    addFill(interfaceStack, to: interfaces)
    addFill(interfaces, to: content)

    let cumulative = makeVStack(spacing: 12)
    addFill(cumulativeHeading, to: cumulative)
    let cumulativeRow = makeHStack(spacing: 20)
    addRow(receivedCell, to: cumulativeRow)
    addRow(sentCell, to: cumulativeRow)
    receivedCell.widthAnchor.constraint(equalTo: sentCell.widthAnchor).isActive = true
    addFill(cumulativeRow, to: cumulative)
    addFill(cumulative, to: content)

    let outer = makeVStack(spacing: 12)
    addFill(content, to: outer)
    addFill(PanelFooterBar(actions: actions), to: outer)
    return outer
  }

  private func makeDividerColumn() -> NSView {
    let column = makeVStack(spacing: 0)
    let divider = PanelDividerView()
    divider.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      divider.widthAnchor.constraint(equalToConstant: 1),
      divider.heightAnchor.constraint(equalToConstant: 44),
    ])
    addRow(divider, to: column)
    return column
  }

  override func applyModel() {
    let available = model.networkError == nil && !model.network.interfaces.isEmpty
    let status: String
    if model.networkError != nil {
      status = "暂不可用"
    } else if model.network.interfaces.isEmpty {
      status = "未连接"
    } else {
      status = "已连接"
    }
    header.update(status: status, available: available)

    let down = DisplayFormat.rate(model.network.download, bits: model.preferences.bits)
    let up = DisplayFormat.rate(model.network.upload, bits: model.preferences.bits)
    downloadBlock.update(
      value: model.networkError == nil ? firstPart(down) : "—", unit: secondPart(down))
    uploadBlock.update(value: model.networkError == nil ? firstPart(up) : "—", unit: secondPart(up))

    let showsError = model.networkError != nil
    if let error = model.networkError {
      errorLabel.stringValue = error
    }
    if errorRowVisible != showsError {
      errorRowVisible = showsError
      errorLabel.isHidden = !showsError
      setNeedsContentSizeUpdate()
    }

    chart.update(
      points: model.networkHistory.elements, seconds: 60, showsSecondSeries: true,
      bits: model.preferences.bits)

    let interfaceNames = model.network.interfaces.map(\.name)
    if interfaceNames != orderedInterfaceNames {
      rebuildInterfaceRows(names: interfaceNames)
    }
    for rate in model.network.interfaces {
      interfaceRows[rate.name]?.update(
        displayName: model.interfaceNames[rate.name] ?? rate.name, interface: rate,
        bits: model.preferences.bits)
    }
    let automatic = model.preferences.interface.isEmpty
    interfaceHeading.update(title: nil, detail: automatic ? "自动选择" : model.preferences.interface)
    let showsEmptyRow = model.network.interfaces.isEmpty
    if emptyRowVisible != showsEmptyRow {
      emptyRowVisible = showsEmptyRow
      emptyInterfaceLabel.isHidden = !showsEmptyRow
      setNeedsContentSizeUpdate()
    }

    receivedCell.update(title: nil, value: DisplayFormat.bytes(model.network.received))
    sentCell.update(title: nil, value: DisplayFormat.bytes(model.network.sent))
  }

  private func rebuildInterfaceRows(names: [String]) {
    orderedInterfaceNames = names
    setNeedsContentSizeUpdate()
    for view in interfaceStack.arrangedSubviews {
      interfaceStack.removeArrangedSubview(view)
      view.removeFromSuperview()
    }
    interfaceRows.removeAll()
    for name in names {
      let displayName = model.interfaceNames[name] ?? name
      let row = NetworkInterfaceRowView(
        name: name, displayName: displayName, bits: model.preferences.bits)
      interfaceRows[name] = row
      addFill(row, to: interfaceStack, spacingAfter: 12)
    }
  }

  private func firstPart(_ formatted: String) -> String {
    formatted.split(separator: " ", maxSplits: 1).first.map(String.init) ?? "—"
  }

  private func secondPart(_ formatted: String) -> String {
    let parts = formatted.split(separator: " ", maxSplits: 1).map(String.init)
    return parts.count > 1 ? parts[1] : ""
  }
}
