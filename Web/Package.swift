// swift-tools-version: 6.0
// SwiftUI for a web page. The module is called SwiftUI: off Apple's platforms the name is free, so
// an app's `import SwiftUI` finds it. It's OpenSwiftUI with what that doesn't have yet, or only has
// with CoreText and UIKit, drawn as iOS draws it. Expects the other packages beside this
// repository, as OPENSWIFTUI_USE_LOCAL_DEPS does.
import PackageDescription

let engine: [Target.Dependency] = [
    .product(name: "OpenSwiftUI", package: "OpenSwiftUI"),
    .product(name: "OpenObservation", package: "OpenObservation"),
    .product(name: "OpenCoreGraphicsShims", package: "OpenCoreGraphics"),
]
let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Web",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "SwiftUI", targets: ["SwiftUI"]),
        .library(name: "Observation", targets: ["Observation"]),
        .library(name: "SwiftUIWebHost", targets: ["SwiftUIWebHost", "TrueType"]),
    ],
    dependencies: [
        .package(path: ".."),
        .package(path: "../../OpenObservation"),
        .package(path: "../../OpenCoreGraphics"),
    ],
    targets: [
        // Fonts read from TrueType files: advances, outlines, line breaking. No dependency.
        .target(name: "TrueType", swiftSettings: v5),
        // Hosts a view, sends it touches, and writes its display list as SVG. It reaches
        // OpenSwiftUICore's `package` declarations with `@testable import`: a release build
        // needs `-Xswiftc -enable-testing`.
        .target(name: "SwiftUIWebHost", dependencies: engine + ["TrueType"], swiftSettings: v5),
        .target(name: "Observation", dependencies: [.product(name: "OpenObservation", package: "OpenObservation")]),
        .target(name: "SwiftUI", dependencies: engine + ["SwiftUIWebHost", "TrueType"], swiftSettings: v5),
    ]
)
