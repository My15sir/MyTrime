// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import SwiftUI
import UIKit

/// P0 阶段的最小主界面：说明如何在系统设置里启用键盘，并提供跳转入口。
/// 方案选择、部署、开关选项等在后续阶段接入。
struct ContentView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section("启用 MyTrime 键盘") {
                    step(1, "打开「设置」")
                    step(2, "进入「通用」→「键盘」")
                    step(3, "点「添加新键盘」，在「第三方键盘」中选择 MyTrime")
                    step(4, "点开 MyTrime，打开「允许完全访问」")
                }

                Section {
                    Button {
                        openKeyboardSettings()
                    } label: {
                        Label("打开键盘设置", systemImage: "keyboard")
                    }
                } footer: {
                    Text("在任意输入框中长按地球键可切换输入法；未开启完全访问时，键盘只能使用受限功能。")
                }

                Section("关于") {
                    LabeledContent("应用组", value: AppGroup.appGroupIdentifier)
                    LabeledContent("用户词典目录", value: AppGroup.rimeUserDirectoryName)
                }
            }
            .navigationTitle("MyTrime")
        }
    }

    private func step(_ index: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(index)")
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(minWidth: 16, alignment: .trailing)
            Text(text)
        }
    }

    private func openKeyboardSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
            return
        }
        openURL(url)
    }
}

#Preview {
    ContentView()
}
