// swift-tools-version:5.9
// Builds with the Command Line Tools alone (no Xcode). ./build.sh wraps the binary into DynSys.app.
import PackageDescription

let package = Package(
    name: "DynSys",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "DynSys", path: "DynSys"),
    ]
)
