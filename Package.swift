// swift-tools-version: 5.9

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "FieldScan",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .iOSApplication(
            name: "FieldScan",
            targets: ["AppModule"],
            bundleIdentifier: "com.yourname.fieldscan",
            teamIdentifier: "",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .sparkle),
            accentColor: .presetColor(.pink),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait
            ],
            capabilities: [
                .bluetoothAlways(purposeString: "FieldScan listens for nearby Bluetooth Low Energy broadcasts to show and classify devices around you."),
                .locationWhenInUse(purposeString: "FieldScan tags flagged devices with where you were when they were seen, so you can view them on a map and export them.")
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
