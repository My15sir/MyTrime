// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Combine
import Foundation
import MyTrimeCore
import RimeBridge

/// 主界面的引擎状态：直接加载 `RimeShared/build/` 里的预编译词库，不再部署。
///
/// 主 App 的引擎只服务“键盘预览”与状态展示；`user_data_dir` 用主 App 自己的
/// `Application Support/Rime`（与键盘扩展的沙盒目录互相独立，App Group 可用时
/// 键盘会用自己的共享目录，将来再统一共享用户词库）。
@MainActor
final class AppViewModel: ObservableObject {

    enum EngineState: Equatable {
        case idle
        case ready
        case failed(message: String)
    }

    @Published private(set) var engineState: EngineState = .idle
    @Published private(set) var prebuiltInfo: PrebuiltDataInfo?
    @Published private(set) var selectedSchemaId: String = AppGroup.defaultSchemaId

    let environment: AppEnvironment
    /// 扩展注册与运行环境诊断（启动时采集一次，内容不会在进程内变化）。
    let diagnostics: DiagnosticsReport

    private let engine: RimeEngine?
    private let defaults: UserDefaults
    private var previewEngineCache: RimeInputEngine?

    /// UI 测试启动参数：清掉跨用例持久化的方案选择与符号历史。
    static let uiTestResetStateArgument = "-MyTrimeUITestResetState"
    /// UI 测试启动参数：重置时保留键盘设置，用来验证重启后仍然生效。
    static let uiTestKeepSettingsArgument = "-MyTrimeUITestKeepSettings"

    init(environment: AppEnvironment = .resolve()) {
        self.environment = environment
        self.diagnostics = DiagnosticsCollector.collect(environment: environment)
        self.engine = RimeEngine()

        self.defaults = environment.appGroupIdentifier.flatMap { UserDefaults(suiteName: $0) } ?? .standard
        // UI 测试隔离：每个用例都是全新启动，但 UserDefaults 会跨用例保留，
        // 前一个用例切的方案会污染后一个（P4 CI：双拼泄漏导致 nihao→“你哈偶”）。
        if ProcessInfo.processInfo.arguments.contains(Self.uiTestResetStateArgument) {
            defaults.removeObject(forKey: AppGroup.selectedSchemaIdKey)
            UserDefaults.standard.removeObject(forKey: SymbolHistory.defaultsKey)
            UserDefaults.standard.removeObject(forKey: SymbolHistory.emojiDefaultsKey)
            let appSupport = environment.paths.appSupportDirectory
            try? FileManager.default.removeItem(at: ClipboardStorage.clipboardURL(appSupport: appSupport))
            try? FileManager.default.removeItem(at: ClipboardStorage.phrasesURL(appSupport: appSupport))
            if !ProcessInfo.processInfo.arguments.contains(Self.uiTestKeepSettingsArgument) {
                try? FileManager.default.removeItem(at: ClipboardStorage.settingsURL(appSupport: appSupport))
            }
        }
        self.selectedSchemaId = defaults.string(forKey: AppGroup.selectedSchemaIdKey)
            ?? AppGroup.defaultSchemaId
        if let sharedDataDir = environment.sharedDataDir {
            self.prebuiltInfo = PrebuiltDataInfo.inspect(
                buildDir: sharedDataDir.appendingPathComponent("build", isDirectory: true)
            )
        }
    }

    // MARK: - 派生状态

    var isEngineReady: Bool {
        if case .ready = engineState { return true }
        return false
    }

    /// 引擎状态文案：就绪时为“已就绪”，否则显示失败原因 / 加载中。
    var engineStatusText: String {
        switch engineState {
        case .idle: return "正在加载…"
        case .ready: return "已就绪"
        case let .failed(message): return message
        }
    }

    /// 预编译词库文件数与总大小。
    var prebuiltSummary: String {
        guard let info = prebuiltInfo else { return "缺失" }
        let size = ByteCountFormatter.string(fromByteCount: info.totalBytes, countStyle: .file)
        return "\(info.fileCount) 个文件 · \(size)"
    }

    var librimeVersion: String {
        engine?.librimeVersion ?? "不可用"
    }

    /// “关于”区显示的实际 App Group（侧载重签名后为带 Team ID 的解析结果）。
    var resolvedAppGroupIdentifier: String {
        environment.appGroupIdentifier ?? "未使用（App Group 不可用，回退到各自沙盒）"
    }

    /// 键盘预览页用的引擎。
    ///
    /// 复用主 App 已经 `setup()` 过的 `RimeEngine`，只额外建一个会话并缓存。
    /// 引擎未就绪时返回 nil，预览页会在候选栏显示提示。
    var previewEngine: RimeInputEngine? {
        if let previewEngineCache { return previewEngineCache }
        guard isEngineReady, let engine else { return nil }
        previewEngineCache = RimeInputEngine(engine: engine, schemaId: selectedSchemaId)
        return previewEngineCache
    }

    /// 预览页候选栏的提示（引擎未就绪时）。
    var previewStatusMessage: String? {
        if previewEngine != nil { return nil }
        switch engineState {
        case .idle: return "正在加载内置预编译词库…"
        case let .failed(message): return message
        case .ready: return "无法创建 Rime 会话"
        }
    }

    // MARK: - 生命周期

    /// 界面出现时调用：直接加载预编译词库并建会话。
    func start() async {
        guard case .idle = engineState else { return }

        guard let sharedDataDir = environment.sharedDataDir else {
            engineState = .failed(message: "App bundle 里找不到 RimeShared 共享数据")
            return
        }
        let buildDir = sharedDataDir.appendingPathComponent("build", isDirectory: true)
        let info = PrebuiltDataInfo.inspect(buildDir: buildDir)
        prebuiltInfo = info
        guard let info, info.hasDefaultYaml else {
            engineState = .failed(message: "内置预编译词库缺失（RimeShared/build/default.yaml）")
            return
        }
        guard let engine else {
            engineState = .failed(message: "librime 初始化失败（rime_get_api 返回空）")
            return
        }

        // 主 App 的 user_data_dir 固定在自己的沙盒里；词库产物直接读 RimeShared/build。
        let userDataDir = environment.paths.localRimeDir
        try? FileManager.default.createDirectory(at: userDataDir, withIntermediateDirectories: true)
        engine.setup(sharedDataDir: sharedDataDir.path,
                     userDataDir: userDataDir.path,
                     prebuiltDataDir: buildDir.path,
                     stagingDir: buildDir.path)
        guard engine.configuredUserDataDir == userDataDir.path else {
            engineState = .failed(message: "Rime 用户目录初始化失败")
            return
        }

        let schemas = engine.schemaList()
        guard !schemas.isEmpty else {
            engineState = .failed(message: "预编译词库没有可用方案")
            return
        }
        // 共享数据里的方案可能被改名/删除，兜底回到默认方案。
        if !schemas.contains(where: { $0.schemaId == selectedSchemaId }) {
            selectedSchemaId = AppGroup.defaultSchemaId
            defaults.set(selectedSchemaId, forKey: AppGroup.selectedSchemaIdKey)
        }
        guard let inputEngine = RimeInputEngine(engine: engine, schemaId: selectedSchemaId) else {
            engineState = .failed(message: "无法创建 Rime 会话")
            return
        }
        previewEngineCache = inputEngine
        engineState = .ready
    }
}
