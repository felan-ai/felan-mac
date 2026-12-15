// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "FelanMac",
  platforms: [.macOS(.v26)],
  products: [
    .executable(name: "FelanMac", targets: ["FelanMac"]),
  ],
  targets: [
    .target(name: "FelanCore"),
    .executableTarget(name: "FelanMac", dependencies: ["FelanCore"]),
    .testTarget(name: "FelanCoreTests", dependencies: ["FelanCore"]),
  ],
  swiftLanguageModes: [.v6]
)
