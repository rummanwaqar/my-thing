// swift-tools-version: 6.0
// Protocol and app logic, Foundation and CryptoKit only, so it tests with `swift test` on the Mac.
import PackageDescription

let package = Package(
    name: "MyThingLinkKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "MyThingLinkKit", targets: ["MyThingLinkKit"])],
    targets: [
        .target(name: "MyThingLinkKit"),
        .testTarget(name: "MyThingLinkKitTests", dependencies: ["MyThingLinkKit"]),
    ]
)
