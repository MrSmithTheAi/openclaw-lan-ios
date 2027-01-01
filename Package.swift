// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "OpenClawLANCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "OpenClawLANCore", targets: ["OpenClawLANCore"]),
        .executable(name: "oclan-diag", targets: ["oclan-diag"])
    ],
    dependencies: [
        // swift-crypto re-exports CryptoKit on Apple platforms and provides the same
        // API on Linux, so the core builds and tests on both.
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")
    ],
    targets: [
        .target(
            name: "OpenClawLANCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto")
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "oclan-diag",
            dependencies: ["OpenClawLANCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "OpenClawLANCoreTests",
            dependencies: ["OpenClawLANCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
