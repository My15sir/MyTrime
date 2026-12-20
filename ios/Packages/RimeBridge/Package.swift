// swift-tools-version:5.9
// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later

import PackageDescription

let package = Package(
    name: "RimeBridge",
    platforms: [
        .iOS(.v16)
    ],
    products: [
        .library(name: "RimeBridge", targets: ["RimeBridge"])
    ],
    dependencies: [
        // 路径约定、App Group 解析与诊断格式化在 MyTrimeCore 里实现，
        // 这样它们能在 Linux 上用 `swift test` 跑（不需要 librime）。
        .package(path: "../MyTrimeCore"),
    ],
    targets: [
        // 由 ios/Scripts/build-librime.sh 产出（iOS CI 的 librime job 构建并缓存）。
        .binaryTarget(name: "CRime", path: "../../Vendor/CRime.xcframework"),

        .target(
            name: "RimeBridge",
            dependencies: [
                "CRime",
                .product(name: "MyTrimeCore", package: "MyTrimeCore"),
            ],
            path: "Sources/RimeBridge",
            linkerSettings: [
                // CRime 是 C++ 静态库（librime + 插件 + leveldb + opencc ...）
                .linkedLibrary("c++"),
                .linkedLibrary("z")
            ]
        ),

        .testTarget(
            name: "RimeBridgeTests",
            dependencies: ["RimeBridge"],
            path: "Tests/RimeBridgeTests"
        )
    ]
)
