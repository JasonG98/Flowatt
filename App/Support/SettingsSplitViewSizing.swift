import AppKit
import SwiftUI

/// NavigationSplitView doesn't expose AppKit's sidebar collapse sizing policy.
/// Keep selection/visibility in SwiftUI; only configure the enclosing native split view.
struct SettingsSplitViewSizing: NSViewControllerRepresentable {
  func makeNSViewController(context: Context) -> Controller { Controller() }

  func updateNSViewController(_ controller: Controller, context: Context) {
    controller.configureSplitView()
  }

  final class Controller: NSViewController {
    override func loadView() { view = NSView() }

    override func viewWillAppear() {
      super.viewWillAppear()
      configureSplitView()
    }

    override func viewDidLayout() {
      super.viewDidLayout()
      configureSplitView()
    }

    func configureSplitView() {
      var ancestor = parent
      while let controller = ancestor {
        if let split = controller as? NSSplitViewController {
          for item in split.splitViewItems where item.behavior == .sidebar {
            if item.collapseBehavior != .preferResizingSiblingsWithFixedSplitView {
              item.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
            }
          }
          return
        }
        ancestor = controller.parent
      }
    }
  }
}
