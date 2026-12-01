// swift-tools-version: 6.2
import PackageDescription

let mainActorByDefault: [SwiftSetting] = [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "macos_security_cnssi",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CNSSIWorkflow", targets: ["CNSSIWorkflow"]),
        .library(name: "CNSSICommands", targets: ["CNSSICommands"]),
        .executable(name: "cnssi", targets: ["cnssi"]),
        .executable(name: "cnssi-baseline-generator", targets: ["cnssi-baseline-generator"]),
        .executable(name: "cnssi-merge", targets: ["cnssi-merge"])
    ],
    dependencies: [
        .package(path: "../ComplianceKit"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.3.0")
    ],
    targets: [
        .target(name: "CNSSIWorkflow", dependencies: [
            .product(name: "CKData", package: "compliancekit"),
            .product(name: "ComplianceKitCore", package: "compliancekit"),
            .product(name: "ComplianceKitPersistence", package: "compliancekit")
        ], swiftSettings: mainActorByDefault),
        .target(name: "CNSSICommands", dependencies: [
            "CNSSIWorkflow",
            .product(name: "ArgumentParser", package: "swift-argument-parser")
        ]),
        .executableTarget(name: "cnssi", dependencies: ["CNSSICommands"], swiftSettings: mainActorByDefault),
        .executableTarget(name: "cnssi-baseline-generator", dependencies: ["CNSSICommands"], swiftSettings: mainActorByDefault),
        .executableTarget(name: "cnssi-merge", dependencies: ["CNSSICommands"], swiftSettings: mainActorByDefault),
        .testTarget(name: "CNSSIWorkflowTests", dependencies: ["CNSSIWorkflow"], swiftSettings: mainActorByDefault)
    ]
)
