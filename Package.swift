// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Joulery",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Joulery"),
        .testTarget(name: "JouleryTests", dependencies: ["Joulery"], resources: [.copy("fake-phone.py")]),
    ]
)
