// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Kalon", platforms: [.macOS(.v15)],
    products: [.executable(name: "kalon", targets: ["Kalon"])],
    targets: [
        .executableTarget(name: "Kalon"),  // the bar and its settings app
        .executableTarget(
            name: "kalon-lua", exclude: ["LUA-LICENSE.txt", "prelude.lua"],  // runs one extension
            cSettings: [.define("LUA_USE_POSIX")]),
        .executableTarget(name: "kalon-shrink"),  // makes one picture or video smaller, then ends
        .executableTarget(name: "kalon-record"),  // records the screen, and runs only while it does
        .testTarget(name: "KalonTests", dependencies: ["Kalon", "kalon-record"]),
    ],
    swiftLanguageModes: [.v5])
