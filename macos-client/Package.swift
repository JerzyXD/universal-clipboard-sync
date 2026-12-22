// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClipShareMac",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .executableTarget(
            name: "ClipShareMac",
            path: "Sources/ClipShareMac",
            linkerSettings: [
                .linkedFramework("Network"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("ServiceManagement"),
                .linkedLibrary("sqlite3"),
            ]
        ),
        .testTarget(
            name: "ClipShareMacTests",
            dependencies: ["ClipShareMac"],
            path: "Tests/ClipShareMacTests"
        ),
    ]
)
