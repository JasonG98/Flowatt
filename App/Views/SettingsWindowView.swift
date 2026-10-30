import Observation
import SwiftUI

enum SettingsSection: CaseIterable, Identifiable {
  case settings, network, power, about

  var id: Self { self }
  var title: String {
    switch self {
    case .settings: "通用"
    case .network: "网络"
    case .power: "功率与风扇"
    case .about: "关于"
    }
  }
  var symbol: String {
    switch self {
    case .settings: "gearshape"
    case .network: "network"
    case .power: "bolt"
    case .about: "info.circle"
    }
  }
}

@Observable final class SettingsNavigation {
  var selection = SettingsSection.settings
  var showsFanSetup = false
}

struct SettingsWindowView: View {
  let model: AppModel
  @Bindable var navigation: SettingsNavigation
  @State private var columnVisibility: NavigationSplitViewVisibility = .all

  var body: some View {
    NavigationSplitView(columnVisibility: $columnVisibility) {
      List(
        selection: Binding<SettingsSection?>(
          get: { navigation.selection },
          set: { if let section = $0 { navigation.selection = section } }
        )
      ) {
        ForEach(SettingsSection.allCases) { section in
          Label {
            Text(section.title)
          } icon: {
            Image(systemName: section.symbol).frame(width: 18)
          }
          .tag(section)
        }
      }
      .listStyle(.sidebar)
      .navigationSplitViewColumnWidth(min: 190, ideal: 202, max: 220)
      .toolbar {
        ToolbarItem(placement: .navigation) {
          Button {
            columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
          } label: {
            Label("切换边栏", systemImage: "sidebar.left")
          }
          .help("显示或隐藏边栏")
          .keyboardShortcut("s", modifiers: [.command, .control])
        }
      }
    } detail: {
      Group {
        if navigation.selection == .about {
          SettingsPage(title: "关于", subtitle: "轻量的 macOS 菜单栏监控工具。") {
            AboutView()
          }
        } else {
          SettingsView(model: model, section: navigation.selection)
        }
      }
      .frame(minWidth: 420)
      .background(SettingsSplitViewSizing().frame(width: 0, height: 0))
      .navigationTitle("Flowatt")
    }
    .sheet(isPresented: $navigation.showsFanSetup) {
      FanSetupView(control: model.fanControl)
    }
  }
}
