// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PainelClaude",
    platforms: [.macOS(.v15)],
    // O terminal: a versão 1.99.6, travada pelo código exato que foi auditado.
    dependencies: [.package(url: "https://github.com/migueldeicaza/SwiftTerm.git", revision: "2ac12e98beadedc67cd56e622285a38f369075b8", traits: [])],
    targets: [
        .target(name: "PainelCore"),
        .executableTarget(name: "PainelApp", dependencies: ["PainelCore", .product(name: "SwiftTerm", package: "SwiftTerm")]),
        .testTarget(name: "PainelCoreTests", dependencies: ["PainelCore"]),
        .testTarget(name: "PainelAppTests", dependencies: ["PainelApp", "PainelCore"]),
    ]
)
