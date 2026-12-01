// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "DisplayPilot", platforms: [.macOS(.v14)], products: [
    .executable(name: "PilotMenu", targets:["PilotMenu"]),
    .library(name: "DisplayPilotCore", targets: ["DisplayPilotCore"]),
    .executable(name: "displaypilot-probe", targets: ["DisplayPilotProbe"]),
    .executable(name: "displaypilot", targets: ["DisplayPilotCLI"])
], targets: [.testTarget(name: "DisplayPilotCoreTests", dependencies: ["DisplayPilotCore", "DisplayPilotProbe"]), .executableTarget(name: "DisplayPilotProbe", dependencies: ["DisplayPilotCore"], path: "Tools", sources: ["probe-displays.swift"]), .executableTarget(name:"PilotMenu", dependencies:["DisplayPilotCore"]), .target(name: "DisplayPilotCore"), .executableTarget(name: "DisplayPilotCLI", dependencies: ["DisplayPilotCore"])])
