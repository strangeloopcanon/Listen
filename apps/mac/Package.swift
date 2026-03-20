// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "ListenMac",
  platforms: [
    .macOS(.v14)
  ],
  products: [
    .library(name: "ListenMacCore", targets: ["ListenMacCore"]),
    .executable(name: "ListenMacApp", targets: ["ListenMacApp"]),
    .executable(name: "ListenMacDiagnostics", targets: ["ListenMacDiagnostics"])
  ],
  targets: [
    .target(
      name: "ListenMacCore",
      linkerSettings: [
        .linkedFramework("AVFoundation"),
        .linkedFramework("AudioToolbox"),
        .linkedFramework("CoreAudio"),
        .linkedFramework("CoreGraphics"),
        .linkedFramework("CoreMedia"),
        .linkedFramework("ScreenCaptureKit"),
        .linkedLibrary("sqlite3")
      ]
    ),
    .executableTarget(
      name: "ListenMacApp",
      dependencies: ["ListenMacCore"],
      linkerSettings: [
        .linkedFramework("ServiceManagement")
      ]
    ),
    .executableTarget(
      name: "ListenMacDiagnostics",
      dependencies: ["ListenMacCore"]
    )
  ]
)
