import FlowattCore
import Foundation

/// Pure, Equatable snapshot of the single merged menu-bar item.
///
/// The menu bar redraws only when this snapshot changes. Precise hover text changes faster than
/// the image (one decimal), so `Text` is gated separately from `Display`.
struct MergedMenuBarPresentation: Equatable {
  struct Display: Equatable {
    var download: String
    var upload: String
    var powerValue: String
    var downloadActive: Bool
    var uploadActive: Bool
    var forced: Bool
    var mode: MenuBarContent
  }

  struct Text: Equatable {
    var accessibilityLabel: String
    var toolTip: String
  }

  var display: Display
  var text: Text

  static func make(
    network: NetworkSample, error: String?, bits: Bool, watts: Double?, forced: Bool,
    source: String, preference: MenuBarContent
  ) -> Self {
    let mode = preference.effective(forced: forced)
    let available = error == nil && !network.interfaces.isEmpty
    let download = available ? DisplayFormat.statusRate(network.download, bits: bits) : "—"
    let upload = available ? DisplayFormat.statusRate(network.upload, bits: bits) : "—"
    let powerValue = DisplayFormat.statusWattValue(watts)
    let activity = activity(
      download: network.download, upload: network.upload, available: available)
    let display = Display(
      download: download,
      upload: upload,
      powerValue: powerValue,
      downloadActive: activity.download,
      uploadActive: activity.upload,
      forced: forced,
      mode: mode)

    let precise = DisplayFormat.watts(watts)
    let powerText = forced ? "\(precise)，风扇强制模式" : precise
    var label = "Flowatt"
    switch mode {
    case .all:
      label +=
        available
        ? "，下载 \(download)，上传 \(upload)，整机功耗 \(powerText)"
        : "，网速数据暂不可用，整机功耗 \(powerText)"
    case .network:
      label +=
        available
        ? " 网速，下载 \(DisplayFormat.rate(network.download, bits: bits))，上传 "
          + DisplayFormat.rate(network.upload, bits: bits)
        : " 网速，数据暂不可用"
    case .power: label += " 整机功耗 \(powerText)"
    }

    var tooltip = "Flowatt · "
    switch mode {
    case .all: tooltip += "↓ \(download)  ↑ \(upload)  ·  整机 \(precise)"
    case .network: tooltip += "↓ \(download)  ↑ \(upload)"
    case .power: tooltip += "整机 \(precise)"
    }
    if mode.includesPower { tooltip += " · \(source)" }
    tooltip += "\n左键查看详情，右键打开菜单"
    return Self(display: display, text: Text(accessibilityLabel: label, toolTip: tooltip))
  }

  static func activity(download: Double, upload: Double, available: Bool) -> (
    download: Bool, upload: Bool
  ) {
    (
      download: available && download.isFinite && download > 0,
      upload: available && upload.isFinite && upload > 0
    )
  }
}
