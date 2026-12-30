// swift-tools-version:5.9
// Only for the headless version. The Mac app is built by build.sh.
import PackageDescription

let package = Package(
    name: "sanad",
    targets: [.executableTarget(name: "sanad", path: "Sources", sources: ["Agents", "App/Saved.swift", "App/Terminal.swift"])]
)
