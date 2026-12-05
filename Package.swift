// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AgentStatus",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure domain: status mapping, merging, transitions. No file or network I/O.
        .target(name: "AgentStatusCore"),
        // Adapters (files, ntfy, macOS notifications) and the SwiftUI menu bar app.
        .executableTarget(name: "AgentStatus", dependencies: ["AgentStatusCore"]),
        .testTarget(name: "AgentStatusCoreTests", dependencies: ["AgentStatusCore"]),
    ]
)
