// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import RimeBridge
import SwiftUI
import UIKit

/// 主界面：部署状态 + 输入方案选择 + 键盘预览 + 启用说明 + 扩展注册诊断。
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
                diagnosticsSection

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
                Text("首次部署要编译约 16MB 词典数据，约需 1 分钟；请保持前台，部署期间屏幕不会熄灭。")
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
            step(1, "打开「设置」›「通用」›「键盘」›「键盘」›「添加新键盘…」")
            step(2, "在「第三方键盘」中选择 MyTrime")
            step(3, "点开 MyTrime，打开「允许完全访问」——不打开则键盘读不到词库")
            step(4, "在任意输入框长按地球键切到 MyTrime")

            Button {
                openKeyboardSettings()
            } label: {
                Label("打开键盘设置", systemImage: "keyboard")
            }
            .accessibilityIdentifier("enable.openSettings")
        } header: {
            Text("启用 MyTrime 键盘")
        } footer: {
            Text("词库放在 App Group 共享容器里，没有「允许完全访问」权限时键盘读不到它，只能输入英文。")
        }
    }

    // MARK: - 诊断（P6）

    @ViewBuilder
    private var diagnosticsSection: some View {
        let report = model.diagnostics
        Section {
            Text(extensionSummary(report))
                .font(.footnote)
                .foregroundStyle(report.keyboardExtensions.isEmpty ? Color.red : Color.secondary)
                .accessibilityIdentifier("diagnostics.keyboardExtension")

            Text(bundleIdentifierSummary(report))
                .font(.footnote)
                .foregroundStyle(report.mismatchedExtensionIdentifiers.isEmpty ? Color.secondary : Color.red)
                .accessibilityIdentifier("diagnostics.bundleId")

            Text(appGroupSummary(report))
                .font(.footnote)
                .foregroundStyle(report.appGroupWritable == false ? Color.red : Color.secondary)
                .accessibilityIdentifier("diagnostics.appGroup")

            Text(altAppGroupsSummary(report))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("diagnostics.altAppGroups")

            Text(entitlementGroupsSummary(report))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("diagnostics.entitlementGroups")

            Text(triedCandidatesSummary(report))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("diagnostics.candidates")

            Button {
                UIPasteboard.general.string = report.formattedText()
            } label: {
                Label("复制诊断信息", systemImage: "doc.on.doc")
            }
            .accessibilityIdentifier("diagnostics.copy")
        } header: {
            Text("诊断")
        } footer: {
            Text("设置里找不到键盘时先看这里：确认扩展随 App 打包、扩展 Bundle ID 以主 App 为前缀、App Group 可写。侧载时不要勾选“移除扩展”类选项，必要时重新签名安装。")
        }
    }

    private func extensionSummary(_ report: DiagnosticsReport) -> String {
        guard !report.keyboardExtensions.isEmpty else {
            return DiagnosticsReport.missingExtensionMessage
        }
        return report.keyboardExtensions
            .map { "\($0.bundleIdentifier)（\($0.extensionPointIdentifier)）" }
            .joined(separator: "\n")
    }

    private func bundleIdentifierSummary(_ report: DiagnosticsReport) -> String {
        let app = "主 App：\(report.appBundleIdentifier)"
        guard !report.keyboardExtensions.isEmpty else {
            return app + "\n扩展：未找到"
        }
        let ext = "扩展：" + report.keyboardExtensions.map(\.bundleIdentifier).joined(separator: ", ")
        if report.mismatchedExtensionIdentifiers.isEmpty {
            return app + "\n" + ext + "\n扩展 ID 前缀校验通过"
        }
        return app + "\n" + ext + "\n" + DiagnosticsReport.bundleIdentifierMismatchMessage
    }

    private func appGroupSummary(_ report: DiagnosticsReport) -> String {
        guard let identifier = report.appGroupIdentifier else {
            return "App Group：未解析到可用容器（未签名或缺 entitlement）"
        }
        let writable: String
        switch report.appGroupWritable {
        case .some(true): writable = "容器可写"
        case .some(false): writable = "容器不可写"
        case .none: writable = "容器未探测"
        }
        return "App Group：\(identifier)（\(writable)）"
    }

    private func altAppGroupsSummary(_ report: DiagnosticsReport) -> String {
        if report.altAppGroups.isEmpty {
            return "ALTAppGroups：无"
        }
        return "ALTAppGroups：" + report.altAppGroups.joined(separator: ", ")
    }

    private func entitlementGroupsSummary(_ report: DiagnosticsReport) -> String {
        if report.entitlementGroups.isEmpty {
            return "签名中的 App Group：无"
        }
        return "签名中的 App Group：" + report.entitlementGroups.joined(separator: ", ")
    }

    private func triedCandidatesSummary(_ report: DiagnosticsReport) -> String {
        if report.triedCandidates.isEmpty {
            return "尝试过的候选：无"
        }
        return "尝试过的候选：" + report.triedCandidates.joined(separator: ", ")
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
