// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "dbar", platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "dbar", path: "Sources/dbar"),  // the bar and its settings app
        .executableTarget(
            name: "dbar-lua", path: "Sources/dbar-lua", exclude: ["LUA-LICENSE.txt", "prelude.lua"],  // runs one extension
            cSettings: [.define("LUA_USE_POSIX")]),
        .executableTarget(name: "dbar-shrink", path: "Sources/dbar-shrink"),  // makes one picture or video smaller, then ends
        .testTarget(name: "dbarTests", dependencies: ["dbar"]),
    ],
    swiftLanguageModes: [.v5])
