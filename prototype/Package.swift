// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "dbar", platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "dbar", path: "Sources/Kalon"),  // the bar and its settings app
        .executableTarget(
            name: "dbar-lua", path: "Sources/kalon-lua", exclude: ["LUA-LICENSE.txt", "prelude.lua"],  // runs one extension
            cSettings: [.define("LUA_USE_POSIX")]),
        .executableTarget(name: "dbar-shrink", path: "Sources/kalon-shrink"),  // makes one picture or video smaller, then ends
        .testTarget(name: "dbarTests", dependencies: ["dbar"], path: "Tests/KalonTests"),
    ],
    swiftLanguageModes: [.v5])
