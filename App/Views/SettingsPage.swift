import SwiftUI

/// Shared readable width and margins for every settings page, including About.
struct SettingsPage<Content: View>: View {
  let title: String
  var subtitle = ""
  @ViewBuilder let content: Content

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        VStack(alignment: .leading, spacing: 6) {
          Text(title).font(.system(size: 22, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
          if !subtitle.isEmpty {
            Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        content
      }
      .frame(maxWidth: 540)
      .padding(.horizontal, 24)
      .padding(.top, 20)
      .padding(.bottom, 24)
      .frame(maxWidth: .infinity, alignment: .top)
    }
  }
}
