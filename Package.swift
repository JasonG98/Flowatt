// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "Flowatt",
  platforms: [.macOS("27.0")],
  products: [
    .executable(name: "Flowatt", targets: ["Flowatt"]),
    .executable(name: "FlowattHelper", targets: ["FlowattHelper"]),
    .executable(name: "flowatt-probe", targets: ["FlowattProbe"]),
    .library(name: "FlowattCore", targets: ["FlowattCore"]),
  ],
  targets: [
    .target(name: "FlowattCore", path: "Packages/FlowattCore"),
    .target(name: "FlowattShared", path: "Packages/FlowattShared"),
    .target(
      name: "FlowattC", path: "Packages/FlowattC", publicHeadersPath: "include",
      linkerSettings: [.linkedFramework("IOKit")]),
    .target(
      name: "FlowattPlatform", dependencies: ["FlowattCore", "FlowattShared", "FlowattC"],
      path: "Packages/FlowattPlatform",
      linkerSettings: [
        .linkedFramework("IOKit"), .linkedFramework("SystemConfiguration"),
        .linkedFramework("Security"),
      ]),
    .executableTarget(
      name: "Flowatt", dependencies: ["FlowattCore", "FlowattShared", "FlowattPlatform"],
      path: "App", swiftSettings: [.defaultIsolation(MainActor.self)],
      linkerSettings: [
        .linkedFramework("AppKit"), .linkedFramework("SwiftUI"),
        .linkedFramework("ServiceManagement"),
      ]),
    .executableTarget(
      name: "FlowattHelper", dependencies: ["FlowattCore", "FlowattShared", "FlowattPlatform"],
      path: "Helper"),
    .executableTarget(
      name: "FlowattProbe", dependencies: ["FlowattCore", "FlowattPlatform"], path: "Tools/Probe"),
    .testTarget(
      name: "FlowattCoreTests", dependencies: ["FlowattCore"], path: "Tests/FlowattCoreTests"),
    .testTarget(
      name: "FlowattPlatformTests", dependencies: ["FlowattPlatform"],
      path: "Tests/FlowattPlatformTests"),
    .testTarget(
      name: "FlowattAppTests", dependencies: ["Flowatt"], path: "Tests/FlowattAppTests"),
  ],
  swiftLanguageModes: [.v6]
)
