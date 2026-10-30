import SwiftUI

struct AboutView: View {
  private var version: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
  }
  private var build: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      HStack(spacing: 14) {
        Image(nsImage: NSApplication.shared.applicationIconImage).resizable()
          .frame(width: 52, height: 52).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 5) {
          Text("Flowatt").font(.system(size: 20, weight: .semibold))
          Text("版本 \(version) (\(build))").font(.system(size: 12)).foregroundStyle(.secondary)
        }
      }
      Text("无账号、无遥测，不保存监控历史。")
        .font(.system(size: 12)).foregroundStyle(.secondary)
      Divider()
      VStack(alignment: .leading, spacing: 12) {
        Text("MIT License").font(.system(size: 12)).foregroundStyle(.secondary)
        if let address = Bundle.main.object(forInfoDictionaryKey: "FlowattRepositoryURL")
          as? String,
          let url = URL(string: address), url.scheme == "https"
        {
          Link("开源仓库", destination: url)
        }
        Link(
          "SMC 接口参考：Stats · Serhiy Mytrovtsiy",
          destination: URL(string: "https://github.com/exelban/stats")!)
        Button("许可证与致谢") {
          if let url = Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md") {
            NSWorkspace.shared.open(url)
          }
        }.controlSize(.small)
      }.font(.system(size: 12))
      Text("© 2026 Flowatt contributors")
        .font(.system(size: 11)).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
