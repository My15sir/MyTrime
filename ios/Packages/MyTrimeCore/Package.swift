// swift-tools-version:5.9
// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import PackageDescription

let package = Package(
    name: "MyTrimeCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "MyTrimeCore",
            targets: ["MyTrimeCore"]
        ),
    ],
    targets: [
        .target(
            name: "MyTrimeCore",
            path: "Sources/MyTrimeCore"
        ),
        .testTarget(
            name: "MyTrimeCoreTests",
            dependencies: ["MyTrimeCore"],
            path: "Tests/MyTrimeCoreTests"
        ),
    ]
)
