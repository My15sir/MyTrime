// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import MyTrimeCore
import RimeBridge
import SwiftUI
import UIKit

/// 主界面：词库状态 + 键盘预览 + 启用说明 + 扩展注册诊断 + 关于。
@MainActor
struct ContentView: View {
    @Environment(\.openURL) private var openURL
    @StateObject private var model: AppViewModel

    /// 不用 `= AppViewModel()` 默认参数：项目为 Swift 5 语言模式，
    /// 默认参数表达式总在 nonisolated 上下文求值，调用 `@MainActor` 初始化器
    /// 会编译失败；改为在（`@MainActor` 的）init 体内构造。
    init(model: AppViewModel? = nil) {
        _model = StateObject(wrappedValue: model ?? AppViewModel())
    }

    var body: some View {
        NavigationStack {
            List {
                librarySection
                previewSection
                enableSection
                diagnosticsSection

                Section("关于") {
                    LabeledContent("应用组", value: model.resolvedAppGroupIdentifier)
                    LabeledContent("用户词库目录", value: AppGroup.rimeUserDirectoryName)
                    LabeledContent("librime", value: model.librimeVersion)
                }
            }
            .navigationTitle("MyTrime")
            .task { await model.start() }
        }
    }

    // MARK: - 词库

    @ViewBuilder
    private var librarySection: some View {
        Section {
            // UI 测试的锚点（`MyTrimeUITests` 等它变成“已就绪”）。
            // 不用 LabeledContent：那样标识符会落在聚合容器上，label 不可控；
            // 单独给值文字挂标识符，`app.staticTexts["engine.status"]` 就是它。
            HStack {
                Text("状态")
                Spacer()
                Text(model.engineStatusText)
                    .foregroundStyle(model.isEngineReady ? Color.secondary : Color.red)
                    .accessibilityIdentifier("engine.status")
            }

            LabeledContent("词库", value: "内置预编译词库")
            LabeledContent("预编译文件", value: model.prebuiltSummary)
            LabeledContent("librime", value: model.librimeVersion)
        } header: {
            Text("词库")
        } footer: {
            Text("词库在构建时由 librime 预编译并随 App 打包在 RimeShared/build 中，安装后直接加载，无需等待部署。")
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

    // MARK: - 启用说明

    private var enableSection: some View {
        Section {
            step(1, "打开「设置」›「通用」›「键盘」›「键盘」›「添加新键盘…」")
            step(2, "在「第三方键盘」中选择 MyTrime")
            step(3, "可选：打开「允许完全访问」可让将来的用户词库在 App 与键盘间共享；当前不开也能用中文")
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
            Text("词库随 App 打包在 RimeShared 中，无需等待部署；不打开「允许完全访问」也能输入中文。")
        }
    }

    // MARK: - 诊断（P6 / P8）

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

            Text(prebuiltSummary(report))
                .font(.footnote)
                .foregroundStyle(report.prebuiltDataFileCount == nil ? Color.red : Color.secondary)
                .accessibilityIdentifier("diagnostics.prebuilt")

            Button {
                UIPasteboard.general.string = report.formattedText()
            } label: {
                Label("复制诊断信息", systemImage: "doc.on.doc")
            }
            .accessibilityIdentifier("diagnostics.copy")
        } header: {
            Text("诊断")
        } footer: {
            Text("设置里找不到键盘时先看这里：确认扩展随 App 打包、扩展 Bundle ID 以主 App 为前缀、预编译词库随 IPA 打包在 RimeShared/build。侧载时不要勾选“移除扩展”类选项，必要时重新签名安装。")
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

    private func prebuiltSummary(_ report: DiagnosticsReport) -> String {
        if let count = report.prebuiltDataFileCount {
            return "预编译词库：\(count) 个文件"
        }
        return "预编译词库：缺失（请重新安装 MyTrime）"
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
    ContentView(model: AppViewModel(environment: .preview))
}
