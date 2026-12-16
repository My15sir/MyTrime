// swift-tools-version:5.9
// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import PackageDescription

// 键盘 UI 组件包：主 App 的“键盘预览”与键盘扩展共用同一套视图。
//
// 刻意**不**依赖 RimeBridge：视图只吃 MyTrimeCore 的值类型（KeyboardLayout /
// InputSnapshot / KeyboardColorScheme），引擎由宿主注入，这样主 App、扩展与
// 单测可以各用各的引擎实现。
let package = Package(
    name: "KeyboardUI",
    platforms: [
        .iOS(.v16)
    ],
    products: [
        .library(name: "KeyboardUI", targets: ["KeyboardUI"])
    ],
    dependencies: [
        .package(path: "../MyTrimeCore"),
    ],
    targets: [
        .target(
            name: "KeyboardUI",
            dependencies: [
                .product(name: "MyTrimeCore", package: "MyTrimeCore"),
            ],
            path: "Sources/KeyboardUI"
        ),
    ]
)
