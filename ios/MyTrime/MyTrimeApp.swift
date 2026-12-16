// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

@main
struct MyTrimeApp: App {
    /// UI 测试用：带 `-MyTrimeUITestDarkMode` 启动时强制深色。
    /// `XCUIDevice.appearance` 在 CI 模拟器上切换不可靠（P3 首轮截图前后逐字节
    /// 相同），因此深色模式由启动参数确定性地打开。
    static let uiTestDarkModeArgument = "-MyTrimeUITestDarkMode"

    private var forcedColorScheme: ColorScheme? {
        ProcessInfo.processInfo.arguments.contains(Self.uiTestDarkModeArgument) ? .dark : nil
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(forcedColorScheme)
        }
    }
}
