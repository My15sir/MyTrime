// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MyTrimeCore
import RimeBridge
import UIKit

/// 主界面的部署状态机：启动时按版本戳决定是否需要部署，部署期间常亮屏幕。
///
/// 为什么部署放在主 App：部署是 librime 的内存峰值来源（十几 MB 数据 + 词典
/// 编译），键盘扩展的内存上限只有 48–77MB，放进去会被系统杀掉
/// （`ios/docs/RESEARCH.md` §7.2）。
@MainActor
final class DeploymentViewModel: ObservableObject {

    enum State: Equatable {
        case idle
        case deploying(startedAt: Date)
        case succeeded(DeploymentStamp)
        case failed(message: String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var schemas: [RimeSchemaInfo] = []
    @Published private(set) var elapsedSeconds: Int = 0
    @Published private(set) var selectedSchemaId: String = AppGroup.defaultSchemaId
    /// App Group 不可用时给用户看的警告文案（nil 表示正常）。
    @Published private(set) var appGroupWarning: String?

    let environment: DeploymentEnvironment
    /// 扩展注册诊断（P6）：启动时采集一次，内容不会在进程内变化。
    let diagnostics: DiagnosticsReport

    private let engine: RimeEngine?
    private let deployer: RimeDeployer?
    private let defaults: UserDefaults
    private var previewEngineCache: RimeInputEngine?
    private var deployTask: Task<Void, Never>?
    private var tickerTask: Task<Void, Never>?

    /// UI 测试启动参数：清掉跨用例持久化的方案选择与符号历史。
    static let uiTestResetStateArgument = "-MyTrimeUITestResetState"

    init(environment: DeploymentEnvironment = .resolve()) {
        self.environment = environment
        self.diagnostics = DiagnosticsCollector.collect(environment: environment)

        let engine = RimeEngine()
        self.engine = engine
        if let engine, let sharedDataDir = environment.sharedDataDir {
            self.deployer = RimeDeployer(engine: engine,
                                         paths: environment.paths,
                                         sharedDataDir: sharedDataDir,
                                         appVersion: environment.appVersion,
                                         appBuild: environment.appBuild)
        } else {
            self.deployer = nil
        }

        self.defaults = environment.appGroupIdentifier.flatMap { UserDefaults(suiteName: $0) } ?? .standard
        // UI 测试隔离：每个用例都是全新启动，但 UserDefaults 会跨用例保留，
        // 前一个用例切的方案会污染后一个（P4 CI：双拼泄漏导致 nihao→“你哈偶”）。
        if ProcessInfo.processInfo.arguments.contains(Self.uiTestResetStateArgument) {
            defaults.removeObject(forKey: AppGroup.selectedSchemaIdKey)
            UserDefaults.standard.removeObject(forKey: SymbolHistory.defaultsKey)
        }
        self.selectedSchemaId = defaults.string(forKey: AppGroup.selectedSchemaIdKey)
            ?? AppGroup.defaultSchemaId
        if !environment.isAppGroupAvailable {
            self.appGroupWarning = "App Group 不可用（未签名构建），键盘将无法读取词库"
        }
    }

    // MARK: - 派生状态

    var isDeploying: Bool {
        if case .deploying = state { return true }
        return false
    }

    /// 键盘预览页用的引擎。
    ///
    /// 复用主 App 已经 `setup()` 过的 `RimeEngine`（staging 目录），只额外建一个
    /// 会话；每访问一次都新建会不停开会话，所以缓存一份。未部署完成时返回 nil，
    /// 预览页会在候选栏显示提示。
    var previewEngine: RimeInputEngine? {
        if let previewEngineCache { return previewEngineCache }
        guard let engine, case .succeeded = state else { return nil }
        previewEngineCache = RimeInputEngine(engine: engine, schemaId: selectedSchemaId)
        return previewEngineCache
    }

    /// 预览页候选栏的提示（引擎未就绪时）。
    var previewStatusMessage: String? {
        previewEngine == nil ? "请先在上一页完成部署" : nil
    }

    var librimeVersion: String {
        engine?.librimeVersion ?? "不可用"
    }

    /// “关于”区显示的实际 App Group（侧载重签名后为带 Team ID 的解析结果）。
    var resolvedAppGroupIdentifier: String {
        environment.appGroupIdentifier ?? "未使用（App Group 不可用，已回退沙盒）"
    }

    // MARK: - 生命周期

    /// 界面出现时调用：需要部署就自动开始，否则直接进入“已就绪”。
    ///
    /// 版本戳校验要算整份 RimeShared 的 SHA-256，不能在主线程做（Release 下
    /// 也要几百毫秒，Debug 模拟器上是秒级），因此丢到 detached task 里。
    func start() async {
        guard case .idle = state else { return }

        guard let deployer else {
            state = .failed(message: environment.sharedDataDir == nil
                ? "App bundle 里找不到 RimeShared 共享数据"
                : "librime 初始化失败（rime_get_api 返回空）")
            return
        }

        let stamp = await Task.detached(priority: .userInitiated) { () -> DeploymentStamp? in
            // 先确保引擎已按 staging 初始化：`setup()` 进程内只生效一次，
            // “已是最新、不需要部署”这条路径也必须 setup，否则方案列表为空。
            guard deployer.prepareEngine() else { return nil }
            return deployer.needsDeployment() ? nil : deployer.currentStamp()
        }.value

        guard case .idle = state else { return }
        if let stamp {
            state = .succeeded(stamp)
            reloadSchemas()
        } else {
            beginDeployment(with: deployer)
        }
    }

    /// “重新部署”按钮：无论版本戳如何都强制重跑一次部署。
    func redeploy() {
        guard let deployer else {
            state = .failed(message: "共享数据缺失，无法部署")
            return
        }
        beginDeployment(with: deployer)
    }

    /// 取消等待（librime 的部署线程无法真正中止，但界面不再显示“进行中”）。
    func cancel() {
        deployTask?.cancel()
        deployTask = nil
        finishDeploymentActivity()
        state = .idle
    }

    func selectSchema(_ schemaId: String) {
        guard selectedSchemaId != schemaId else { return }
        selectedSchemaId = schemaId
        defaults.set(schemaId, forKey: AppGroup.selectedSchemaIdKey)
        // 预览页的会话绑在方案上，换方案要重建（下次访问 previewEngine 时）。
        previewEngineCache = nil
    }

    // MARK: - 部署

    private func beginDeployment(with deployer: RimeDeployer) {
        deployTask?.cancel()
        tickerTask?.cancel()

        let startedAt = Date()
        state = .deploying(startedAt: startedAt)
        elapsedSeconds = 0
        // 部署可能持续一分钟以上，熄屏会挂起 App 导致部署半途而废（Hamster #653）。
        UIApplication.shared.isIdleTimerDisabled = true

        tickerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, !Task.isCancelled else { return }
                self.elapsedSeconds = Int(Date().timeIntervalSince(startedAt))
            }
        }

        deployTask = Task { [weak self] in
            let result: Result<DeploymentStamp, Error>
            do {
                result = .success(try await deployer.deploy())
            } catch {
                result = .failure(error)
            }
            guard let self, !Task.isCancelled else { return }
            self.finishDeploymentActivity()
            switch result {
            case let .success(stamp):
                self.state = .succeeded(stamp)
                self.reloadSchemas()
            case let .failure(error):
                self.state = .failed(message: Self.describe(error))
            }
        }
    }

    private func finishDeploymentActivity() {
        tickerTask?.cancel()
        tickerTask = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func reloadSchemas() {
        guard let engine else { return }
        schemas = engine.schemaList()
        // 共享数据里的方案可能被改名/删除，兜底回到默认方案。
        if !schemas.isEmpty, !schemas.contains(where: { $0.schemaId == selectedSchemaId }) {
            selectSchema(AppGroup.defaultSchemaId)
        }
    }

    private static func describe(_ error: Error) -> String {
        if let deployerError = error as? RimeDeployerError {
            return deployerError.description
        }
        if let stagingError = error as? StagingSynchronizerError {
            return stagingError.description
        }
        if let stampError = error as? DeploymentStampError {
            return stampError.description
        }
        return error.localizedDescription
    }
}
