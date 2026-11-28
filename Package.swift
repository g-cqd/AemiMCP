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
        .package(url: "https://github.com/Aemi-Studio/aemi.git", revision: "7aca98cb8cccc833cbfd19f0fee50d29c69df163"),
        .package(url: "https://github.com/g-cqd/AemiJSON.git", revision: "4d3fd43b02889f186178801dc599fdb5615bc4ad"),
        .package(url: "https://github.com/g-cqd/HTTP.git", revision: "a52d1d8f6f08c87a6b77068d82b59dde7ff742eb"),
        .package(url: "https://github.com/apple/swift-collections.git", "1.1.0" ..< "2.0.0"),
        .package(url: "https://github.com/swiftlang/swift-subprocess.git", "1.0.2" ..< "1.1.0", traits: []),
        .package(url: "https://github.com/apple/swift-system.git", "1.5.0" ..< "2.0.0")
    ],
    targets: [
        .target(
            name: "AemiMCP",
            dependencies: [
                .product(name: "AemiDigest", package: "aemi"),
                .product(name: "AemiKernel", package: "aemi"),
                .product(name: "AemiKernels", package: "aemi"),
                .product(name: "AemiRuntime", package: "aemi"),
                .product(name: "AemiJSON", package: "AemiJSON"),
                .product(name: "AemiJSONCore", package: "AemiJSON"),
                .product(name: "AemiJSONRPC", package: "AemiJSON"),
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
                .product(name: "AemiHTTP", package: "HTTP", condition: .when(traits: ["HTTP"]))
            ],
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "AemiMCPTests",
            dependencies: [
                "AemiMCP",
                .product(name: "AemiTesting", package: "aemi"),
                .product(name: "AemiJSON", package: "AemiJSON"),
                .product(name: "AemiJSONCore", package: "AemiJSON"),
                .product(name: "AemiJSONRPC", package: "AemiJSON"),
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
                .product(name: "AemiHTTP", package: "HTTP", condition: .when(traits: ["HTTP"]))
            ],
            swiftSettings: testSettings
        )
    ]
)
