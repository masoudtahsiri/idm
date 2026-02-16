// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "SpeedDL",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "SpeedDL",
            path: "Sources/SpeedDL",
            exclude: [
                "Extensions/SafariWebExtension/content.js",
                "Extensions/SafariWebExtension/background.js",
                "Extensions/SafariWebExtension/popup.html",
                "Extensions/SafariWebExtension/popup.js",
                "Extensions/SafariWebExtension/manifest.json",
                "Extensions/ChromeExtension/content.js",
                "Extensions/ChromeExtension/background.js",
                "Extensions/ChromeExtension/popup.html",
                "Extensions/ChromeExtension/popup.js",
                "Extensions/ChromeExtension/manifest.json",
                "Extensions/ChromeExtension/com.speeddl.native.json",
                "Extensions/ChromeExtension/icons",
            ]
        ),
        .executableTarget(
            name: "SpeedDLNativeHost",
            path: "Sources/SpeedDLNativeHost"
        )
    ]
)
