// swift-tools-version: 6.4
import PackageDescription

let strictSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .treatAllWarnings(as: .error),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .strictMemorySafety()
]

let testSettings: [SwiftSetting] = strictSettings + [.unsafeFlags(["-enable-actor-data-race-checks"])]

let package = Package(
    name: "AemiMCP",
    platforms: [.macOS("15.6"), .iOS(.v18), .tvOS(.v18), .watchOS(.v11), .visionOS(.v2)],
    products: [
        .library(name: "AemiMCP", targets: ["AemiMCP"]),
        .library(name: "AemiMCPHTTP", targets: ["AemiMCPHTTP"])
    ],
    // HTTP: the Streamable HTTP server responder on g-cqd/HTTP. On by default; a stdio-only consumer depends with
    // `traits: []`, and g-cqd/HTTP is then neither resolved nor built.
    traits: [
        .trait(name: "HTTP", description: "AemiMCPHTTP's Streamable HTTP server responder on g-cqd/HTTP."),
        .default(enabledTraits: ["HTTP"])
    ],
    dependencies: [
        .package(url: "https://github.com/g-cqd/Aemi.git", revision: "5e703037a59e4cc3bb4c9fbe3da135092bb9e4e5"),
        .package(url: "https://github.com/g-cqd/AemiJSON.git", revision: "7c6557c35e9597ffeb47c23ca66054ca2d3fd1e7"),
        .package(url: "https://github.com/g-cqd/AemiHTTP.git", revision: "236181ddb86708d08e6c28a09c193fbf8001be67"),
        .package(url: "https://github.com/apple/swift-collections.git", "1.1.0" ..< "2.0.0"),
        .package(url: "https://github.com/swiftlang/swift-subprocess.git", "1.0.2" ..< "1.1.0", traits: []),
        .package(url: "https://github.com/apple/swift-system.git", "1.5.0" ..< "2.0.0")
    ],
    targets: [
        .target(
            name: "AemiMCP",
            dependencies: [
                .product(name: "AemiDigest", package: "Aemi"),
                .product(name: "AemiIO", package: "Aemi"),
                .product(name: "AemiKernel", package: "Aemi"),
                .product(name: "AemiKernels", package: "Aemi"),
                .product(name: "AemiRuntime", package: "Aemi"),
                .product(name: "AemiJSON", package: "AemiJSON"),
                .product(name: "AemiJSONCore", package: "AemiJSON"),
                .product(name: "AemiJSONEngine", package: "AemiJSON"),
                .product(name: "AemiJSONRPC", package: "AemiJSON"),
                .product(name: "HTTPCore", package: "AemiHTTP"),
                .product(name: "HTTPClientSeam", package: "AemiHTTP"),
                .product(name: "OrderedCollections", package: "swift-collections"),
                .product(name: "Subprocess", package: "swift-subprocess"),
                .product(name: "SystemPackage", package: "swift-system", condition: .when(platforms: [.linux]))
            ],
            swiftSettings: strictSettings
        ),
        .target(
            name: "AemiMCPHTTP",
            dependencies: [
                "AemiMCP",
                .product(name: "AemiHTTP", package: "AemiHTTP", condition: .when(traits: ["HTTP"]))
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AemiMCPTests",
            dependencies: [
                "AemiMCP",
                .product(name: "AemiTestKit", package: "Aemi"),
                .product(name: "AemiJSON", package: "AemiJSON"),
                .product(name: "AemiJSONCore", package: "AemiJSON"),
                .product(name: "AemiJSONEngine", package: "AemiJSON"),
                .product(name: "AemiJSONRPC", package: "AemiJSON"),
                .product(name: "HTTPCore", package: "AemiHTTP"),
                .product(name: "HTTPClientSeam", package: "AemiHTTP"),
                .product(name: "OrderedCollections", package: "swift-collections")
            ],
            exclude: ["Client/Fixtures"],
            swiftSettings: testSettings
        ),
        .testTarget(
            name: "AemiMCPHTTPTests",
            dependencies: [
                "AemiMCPHTTP",
                "AemiMCP",
                .product(name: "AemiHTTP", package: "AemiHTTP", condition: .when(traits: ["HTTP"]))
            ],
            swiftSettings: testSettings
        )
    ]
)
