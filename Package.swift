// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Mako",
    platforms: [.macOS("26.0")],
    targets: [.executableTarget(name: "Mako", swiftSettings: [.swiftLanguageMode(.v5)])]
)
