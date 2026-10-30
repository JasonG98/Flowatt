import AppKit

/// Native source-list sidebar for the AppKit settings window.
@MainActor
final class SettingsSidebarController: NSViewController, NSTableViewDataSource, NSTableViewDelegate
{
  private let sections = SettingsSection.allCases
  private let tableView = NSTableView()
  var onSelect: ((SettingsSection) -> Void)?

  override func loadView() {
    let effect = NSVisualEffectView()
    effect.blendingMode = .behindWindow
    effect.state = .followsWindowActiveState
    view = effect
    updateMaterial()

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("section"))
    column.resizingMask = .autoresizingMask
    tableView.addTableColumn(column)
    tableView.headerView = nil
    tableView.style = .sourceList
    tableView.rowHeight = 28
    tableView.selectionHighlightStyle = .regular
    tableView.allowsEmptySelection = false
    tableView.dataSource = self
    tableView.delegate = self
    tableView.backgroundColor = .clear
    tableView.setAccessibilityLabel("设置分区")

    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.documentView = tableView
    scroll.translatesAutoresizingMaskIntoConstraints = false
    effect.addSubview(scroll)
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
      scroll.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
      scroll.topAnchor.constraint(equalTo: effect.safeAreaLayoutGuide.topAnchor),
      scroll.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
    ])
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(accessibilityDisplayOptionsChanged),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    tableView.reloadData()
  }

  func select(_ section: SettingsSection) {
    guard let index = sections.firstIndex(of: section) else { return }
    if tableView.selectedRow != index {
      tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
    }
  }

  @objc private func accessibilityDisplayOptionsChanged() { updateMaterial() }

  /// Reduced transparency uses an opaque window background; increased contrast relies on the
  /// system colours already used by `NSVisualEffectView` and the table's source-list style.
  private func updateMaterial() {
    guard let effect = view as? NSVisualEffectView else { return }
    let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    effect.material = reduce ? .windowBackground : .sidebar
    effect.blendingMode = reduce ? .withinWindow : .behindWindow
  }

  func numberOfRows(in tableView: NSTableView) -> Int { sections.count }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView?
  {
    let section = sections[row]
    let identifier = NSUserInterfaceItemIdentifier("SidebarCell")
    let cell: NSTableCellView
    if let reused = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView
    {
      cell = reused
    } else {
      cell = NSTableCellView()
      cell.identifier = identifier
      let image = NSImageView()
      image.translatesAutoresizingMaskIntoConstraints = false
      let text = NSTextField(labelWithString: "")
      text.translatesAutoresizingMaskIntoConstraints = false
      text.font = .systemFont(ofSize: 13)
      cell.addSubview(image)
      cell.addSubview(text)
      cell.imageView = image
      cell.textField = text
      NSLayoutConstraint.activate([
        image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
        image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        image.widthAnchor.constraint(equalToConstant: 18),
        text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 7),
        text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
        text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
      ])
    }
    cell.imageView?.image = NSImage(
      systemSymbolName: section.symbol, accessibilityDescription: nil)
    cell.imageView?.contentTintColor = .controlAccentColor
    cell.textField?.stringValue = section.title
    cell.setAccessibilityLabel(section.title)
    return cell
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    let row = tableView.selectedRow
    guard row >= 0, row < sections.count else { return }
    onSelect?(sections[row])
  }
}
