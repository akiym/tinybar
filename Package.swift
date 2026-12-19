// swift-tools-version: 6.0
import PackageDescription

var products: [Product] = [
    .library(name: "TinybarCore", targets: ["TinybarCore"])
]
var targets: [Target] = [
    .target(
        name: "TinybarCore",
        dependencies: [.product(name: "TOMLDecoder", package: "TOMLDecoder")],
        resources: [.copy("Resources/safeeval.py")]
    ),
    .testTarget(name: "TinybarCoreTests", dependencies: ["TinybarCore"]),
]

// AppKit に依存する実行ターゲットは macOS でしかビルドできないため、Linux では Core とテストだけを対象にする
#if os(macOS)
products.append(.executable(name: "tinybar", targets: ["tinybar"]))
targets.append(
    .executableTarget(
        name: "tinybar",
        dependencies: ["TinybarCore"],
        linkerSettings: [
            .linkedFramework("Carbon"),
            .linkedFramework("ApplicationServices"),
        ]
    )
)
// AppKit 層の結合テストと、ビルド済みの tinybar を子プロセスで起動する e2e。macOS でだけ回る
targets.append(.testTarget(name: "TinybarAppTests", dependencies: ["tinybar", "TinybarCore"]))
#endif

let package = Package(
    name: "tinybar",
    platforms: [.macOS("27.0")],
    products: products,
    dependencies: [
        .package(url: "https://github.com/dduan/TOMLDecoder", from: "0.4.5")
    ],
    targets: targets
)
