import AppKit
import Testing

@testable import Flowatt

@Test @MainActor func settingsPagesLoadTheirCardsAndControls() {
  for page in makeSettingsPages() {
    // This used to raise NSGenericException during loadView: card constraints were activated
    // before the content was attached, so the settings/about action never presented a window.
    let view = page.view
    view.setFrameSize(NSSize(width: 530, height: 440))
    view.layoutSubtreeIfNeeded()
    page.refresh()
    let cards = descendants(of: CardView.self, in: view)
    if page.section != .about { #expect(!cards.isEmpty) }
    for card in cards {
      #expect(!card.subviews.isEmpty)
      #expect(card.fittingSize.height > 0)
    }
    #expect(!descendants(of: NSControl.self, in: view).isEmpty)
  }
}

@Test @MainActor func settingsPagesFillThePaneAndDoNotScrollWhenContentFits() throws {
  for page in makeSettingsPages() {
    let view = page.view
    for width: CGFloat in [420, 530, 720] {
      view.setFrameSize(NSSize(width: width, height: 388))
      view.layoutSubtreeIfNeeded()
      let scroll = try #require(descendants(of: NSScrollView.self, in: view).first)
      let document = try #require(scroll.documentView)
      let column = try #require(document.subviews.first as? NSStackView)
      let availableWidth = scroll.contentView.bounds.width
      let expectedWidth = min(540, availableWidth - 48)
      #expect(abs(column.frame.width - expectedWidth) < 1, "\(page.section): content width")
      #expect(abs(column.frame.midX - availableWidth / 2) < 1)
      #expect(document.frame.height <= scroll.documentVisibleRect.height + 1, "\(page.section)")
      #expect(scroll.verticalScroller?.isHidden != false, "\(page.section): unnecessary scrollbar")
    }
  }
}

@Test @MainActor func settingsScrollOnlyForActualOverflowAndRecoverAfterResize() throws {
  let scaffold = SettingsPageScaffold(title: "长内容")
  let content = NSView()
  content.heightAnchor.constraint(equalToConstant: 600).isActive = true
  scaffold.addGroup(content)
  let scroll = try #require(descendants(of: NSScrollView.self, in: scaffold.view).first)
  let document = try #require(scroll.documentView)
  for height: CGFloat in [300, 900, 300] {
    scaffold.view.setFrameSize(NSSize(width: 530, height: height))
    scaffold.view.layoutSubtreeIfNeeded()
    #expect((document.frame.height > scroll.documentVisibleRect.height) == (height == 300))
    #expect((scroll.verticalScroller?.isHidden == false) == (height == 300))
    if height == 300 {
      scroll.contentView.scroll(to: NSPoint(x: 0, y: 200))
      scroll.reflectScrolledClipView(scroll.contentView)
      scaffold.view.layoutSubtreeIfNeeded()
      #expect(scroll.documentVisibleRect.minY > 100, "Long pages must actually scroll")
    }
  }
}

@Test @MainActor func fourSidebarSectionsDoNotNeedAScroller() throws {
  let sidebar = SettingsSidebarController()
  sidebar.view.setFrameSize(NSSize(width: 190, height: 388))
  sidebar.view.layoutSubtreeIfNeeded()
  let scroll = try #require(descendants(of: NSScrollView.self, in: sidebar.view).first)
  #expect(scroll.verticalScroller?.isHidden != false)
}

@Test @MainActor func fanSetupStepsKeepTextInsideTheDocument() throws {
  _ = NSApplication.shared
  let parent = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 720, height: 440),
    styleMask: [.titled], backing: .buffered, defer: true)
  parent.isReleasedWhenClosed = false
  let controller = FanSetupSheetController(control: AppModel().fanControl, parent: parent)
  let view = try #require(controller.window?.contentView)
  view.layoutSubtreeIfNeeded()
  let scroll = try #require(descendants(of: NSScrollView.self, in: view).first)
  let document = try #require(scroll.documentView)
  for text in descendants(of: NSTextField.self, in: document) {
    let frame = text.convert(text.bounds, to: document)
    #expect(frame.minX >= 0 && frame.maxX <= document.bounds.maxX + 1, "\(text.stringValue)")
    if text.cell?.wraps == true {
      let needed = text.sizeThatFits(NSSize(width: text.bounds.width, height: 10_000))
      #expect(text.bounds.height + 1 >= needed.height, "Truncated: \(text.stringValue)")
    }
  }
  let bottom = max(0, document.bounds.height - scroll.documentVisibleRect.height)
  scroll.contentView.scroll(to: NSPoint(x: 0, y: bottom))
  scroll.reflectScrolledClipView(scroll.contentView)
  view.layoutSubtreeIfNeeded()
  #expect(abs(scroll.documentVisibleRect.maxY - document.bounds.maxY) < 1)
}

@MainActor
private func makeSettingsPages() -> [SettingsPageController] {
  let model = AppModel()
  return [
    GeneralSettingsPage(model: model, section: .settings),
    NetworkSettingsPage(model: model, section: .network),
    PowerSettingsPage(model: model, section: .power),
    AboutSettingsPage(model: model, section: .about),
  ]
}

@MainActor
func descendants<T: NSView>(of type: T.Type, in view: NSView) -> [T] {
  (view as? T).map { [$0] } ?? view.subviews.flatMap { descendants(of: type, in: $0) }
}
