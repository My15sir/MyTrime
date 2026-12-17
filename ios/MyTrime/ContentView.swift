// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import RimeBridge
import SwiftUI
import UIKit

/// 主界面：启用说明 + 部署状态 + 输入方案选择。
@MainActor
struct ContentView: View {
    @Environment(\.openURL) private var openURL
    @StateObject private var model: DeploymentViewModel

    /// 不用 `= DeploymentViewModel()` 默认参数：项目为 Swift 5 语言模式，
    /// 默认参数表达式总在 nonisolated 上下文求值，调用 `@MainActor` 初始化器
    /// 会编译失败；改为在（`@MainActor` 的）init 体内构造。
    init(model: DeploymentViewModel? = nil) {
        _model = StateObject(wrappedValue: model ?? DeploymentViewModel())
    }

    var body: some View {
        NavigationStack {
            List {
                deploymentSection
                schemaSection
                previewSection

                if let warning = model.appGroupWarning {
                    Section {
                        Label(warning, systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                }

                enableSection

                Section("关于") {
                    LabeledContent("应用组", value: model.resolvedAppGroupIdentifier)
                    LabeledContent("用户词典目录", value: AppGroup.rimeUserDirectoryName)
                    LabeledContent("librime", value: model.librimeVersion)
                }
            }
            .navigationTitle("MyTrime")
            .task { await model.start() }
        }
    }

    // MARK: - 部署

    @ViewBuilder
    private var deploymentSection: some View {
        Section {
            // UI 测试的锚点（`MyTrimeUITests` 等它变成“已就绪”）。
            // 不用 LabeledContent：那样标识符会落在聚合容器上，label 不可控；
            // 单独给值文字挂标识符，`app.staticTexts["deploy.status"]` 就是它。
            HStack {
                Text("状态")
                Spacer()
                Text(statusText)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("deploy.status")
            }

            switch model.state {
            case .idle:
                EmptyView()

            case let .deploying(startedAt):
                HStack(spacing: 10) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 2) {
                        Text("正在编译词典")
                        Text("已用 \(model.elapsedSeconds) 秒")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("首次部署要编译 38MB 词典数据，约需 1 分钟；请保持前台，部署期间屏幕不会熄灭。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("取消", role: .cancel) { model.cancel() }
                    .font(.footnote)
                Text("开始于 \(startedAt.formatted(date: .omitted, time: .standard))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

            case let .succeeded(stamp):
                LabeledContent("版本", value: "\(stamp.appVersion) (\(stamp.appBuild))")
                LabeledContent("部署时间", value: stamp.deployedAt.formatted(date: .numeric, time: .shortened))

            case let .failed(message):
                Label("部署失败", systemImage: "xmark.octagon")
                    .foregroundStyle(.red)
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Button {
                model.redeploy()
            } label: {
                Label("重新部署", systemImage: "arrow.clockwise")
            }
            .disabled(model.isDeploying)
        } header: {
            Text("部署")
        } footer: {
            Text("部署在主 App 内完成，产物写入 App Group 的 \(AppGroup.rimeUserDirectoryName)/build，键盘扩展只读。")
        }
    }

    // MARK: - 输入方案

    @ViewBuilder
    private var schemaSection: some View {
        Section {
            if model.schemas.isEmpty {
                Text(model.isDeploying ? "部署完成后显示方案列表" : "没有可用方案")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.schemas, id: \.schemaId) { schema in
                    Button {
                        model.selectSchema(schema.schemaId)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(schema.name.isEmpty ? schema.schemaId : schema.name)
                                    .foregroundStyle(.primary)
                                Text(schema.schemaId)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if schema.schemaId == model.selectedSchemaId {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: {
            Text("输入方案")
        } footer: {
            Text("选择结果写入 App Group（键 \(AppGroup.selectedSchemaIdKey)），键盘扩展读取后生效。")
        }
    }

    // MARK: - 键盘预览

    @ViewBuilder
    private var previewSection: some View {
        Section {
            NavigationLink {
                KeyboardPreviewView(engine: model.previewEngine,
                                    statusMessage: model.previewStatusMessage)
            } label: {
                Label("键盘预览", systemImage: "keyboard")
            }
            .accessibilityIdentifier("nav.keyboardPreview")
        } header: {
            Text("键盘")
        } footer: {
            Text("预览页与扩展共用同一套视图与输入状态机，输出写入页面上的文本框。")
        }
    }

    // MARK: - 部署状态文案

    private var statusText: String {
        switch model.state {
        case .idle: return "未部署"
        case .deploying: return "正在部署"
        case .succeeded: return "已就绪"
        case .failed: return "部署失败"
        }
    }

    // MARK: - 启用说明

    private var enableSection: some View {
        Section {
            step(1, "打开「设置」")
            step(2, "进入「通用」→「键盘」")
            step(3, "点「添加新键盘」，在「第三方键盘」中选择 MyTrime")
            step(4, "点开 MyTrime，打开「允许完全访问」")

            Button {
                openKeyboardSettings()
            } label: {
                Label("打开键盘设置", systemImage: "keyboard")
            }
        } header: {
            Text("启用 MyTrime 键盘")
        } footer: {
            Text("在任意输入框中长按地球键可切换输入法；未开启完全访问时，键盘只能使用受限功能。")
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
    ContentView(model: DeploymentViewModel(environment: .preview))
}
