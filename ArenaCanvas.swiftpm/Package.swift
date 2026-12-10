// swift-tools-version: 5.9

// Swift Playgrounds app package: open this folder in Swift Playgrounds on iPad
// (4.4 or later) or in Xcode 15+ on a Mac, then press Run.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Arena Canvas",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .iOSApplication(
            name: "Arena Canvas",
            targets: ["AppModule"],
            bundleIdentifier: "app.arenacanvas.ipad",
            displayVersion: "0.1",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .palette),
            accentColor: .presetColor(.blue),
            supportedDeviceFamilies: [
                .pad
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "."
        )
    ]
)
