// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// 两步部署（主 App 专用）：
//
//   1. 在 App 沙盒 `<appSupport>/Rime.staging/` 里完成编译（librime 的
//      `user_data_dir` 就是 staging 目录，`build/` 产物直接落在
//      `staging/build/`）；
//   2. 校验产物后，把 `staging/build/` 原子替换进 App Group 的 `Rime/build/`，
//      最后写版本戳。
//
// 为什么部署必须发生在主 App：部署是 librime 的内存峰值来源
// （`ios/docs/RESEARCH.md` §7.2），键盘扩展内存上限只有 48–77MB。
//
// 为什么主 App 的 `user_data_dir` 固定为 staging 目录：librime 的
// `setup()` 进程内只能生效一次，部署与部署后的会话（方案列表、开关等）
// 必须共用同一个 `user_data_dir`；如果部署用 staging、会话用 App Group，
// 第二次 `setup()` 会被静默忽略，会话就会读到 App Group 里**未更新**的
// `build/`。

import Dispatch
import Foundation
import MyTrimeCore

/// 部署过程中的错误。
public enum RimeDeployerError: Error, CustomStringConvertible {
    /// 共享数据目录（App bundle 内 `RimeShared`）不存在或不是目录。
    case missingSharedData(URL)
    /// `setup()` 已经用另一个 `user_data_dir` 生效过（进程内只允许一次）。
    case engineAlreadyConfigured(userDataDir: String?)
    /// `start_maintenance()` 返回 0：librime 拒绝进入维护模式。
    case deployRejected(fullCheck: Bool)
    /// 部署超时（librime 的部署线程无法被取消，只能报错让用户重试）。
    case timeout(seconds: TimeInterval)
    /// `staging/build/` 里缺少编译产物。
    case missingBuildArtifacts([String])
    /// 部署流程的某一步抛错（staging / commit）。
    case stepFailed(stage: String, underlying: Error)

    public var description: String {
        switch self {
        case let .missingSharedData(url):
            return "共享数据目录不存在：\(url.path)"
        case let .engineAlreadyConfigured(userDataDir):
            return "librime 已用另一个 user_data_dir 初始化：\(userDataDir ?? "nil")"
        case let .deployRejected(fullCheck):
            return "librime 拒绝部署（fullCheck=\(fullCheck)）"
        case let .timeout(seconds):
            return "部署超时（\(Int(seconds)) 秒）"
        case let .missingBuildArtifacts(names):
            return "部署产物缺失：\(names.joined(separator: ", "))"
        case let .stepFailed(stage, underlying):
            return "部署失败（\(stage)）：\(underlying)"
        }
    }
}

/// 主 App 专用的部署器。
///
/// 使用顺序：
/// ```swift
/// let deployer = RimeDeployer(engine: engine, paths: paths,
///                             sharedDataDir: bundleRimeShared,
///                             appVersion: "0.1.0", appBuild: "1")
/// if deployer.needsDeployment() {
///     let stamp = try await deployer.deploy()
/// }
/// ```
public final class RimeDeployer: @unchecked Sendable {

    // MARK: - 常量

    /// 默认超时。38MB 数据在模拟器上首次部署约 1 分钟，真机更慢；
    /// 600 秒足够覆盖最慢的低端设备，同时避免无限“部署中”（Hamster #653）。
    public static let defaultTimeout: TimeInterval = 600

    /// 部署成功后 `build/` 里必须存在的方案编译产物。
    ///
    /// librime 的 `SchemaUpdate` 会为每个方案在 `staging_dir` 里写
    /// `<schema_id>.schema.yaml`（`lever/deployment_tasks.cc:388`），
    /// 文件名恒等于 `default.yaml` 的 `schema_list` 里的 `schema` 值。
    public static let requiredBuildArtifacts = [
        "double_pinyin_flypy.schema.yaml",
        "PY_c.schema.yaml",
        "tigress.schema.yaml",
    ]

    /// 首次部署时对 `default.custom.yaml` / `schema_list` 的“鸡生蛋”处理策略。
    public enum FirstDeploySchemaHandling: String, Sendable {
        /// 依赖共享 `default.yaml` 里已有的 `schema_list`，不创建
        /// `default.custom.yaml`，也不做第二次部署。
        case relyOnSharedDefaultYaml
    }

    /// MyTrime 的选择：**不处理**，直接依赖共享数据里的 `schema_list`。
    ///
    /// 与 Hamster 的差异（`Packages/HamsterKeyboardKit/Sources/RimeContext/RimeContext.swift:255-281`）：
    /// Hamster 的 SharedSupport 里没有可用的 `schema_list`，`getSchemas()`
    /// 要等首次部署后才生成，于是它先创建空的 `default.custom.yaml`、再用
    /// `getAvailableRimeSchemas()` 兜底写入，写完 shutdown 并**再 fullCheck
    /// 部署一次**——代价是首次启动要跑两遍部署。
    ///
    /// MyTrime 的 `app/src/main/assets/shared/default.yaml` 已经写死
    /// `schema_list: [double_pinyin_flypy, PY_c, tigress]`，librime 的
    /// `WorkspaceUpdate` 直接读共享目录里的 `default.yaml` 就能拿到方案列表，
    /// 部署前后 `get_schema_list()` 都可用。因此这里既不需要创建
    /// `default.custom.yaml`，也不需要二次部署。
    public static let firstDeploySchemaHandling: FirstDeploySchemaHandling = .relyOnSharedDefaultYaml

    // MARK: - 依赖

    private let engine: RimeEngine
    private let paths: RimePaths
    private let sharedDataDir: URL
    private let appVersion: String
    private let appBuild: String
    private let fileManager: FileManager
    private let synchronizer: StagingSynchronizer

    /// 部署串行化：两个部署同时跑会互相清空 staging。
    private let stateLock = NSLock()
    private var isDeploying = false
    /// 后台 `engine.deploy` 是否仍在执行。超时后 deploySynchronously 会先返回，
    /// 但 librime 仍在向 staging 写编译产物；此时若允许新的部署，prepareStaging
    /// 会删除正在写入的目录。因此只有引擎真正返回后才清除该标志。
    private var engineDeployInFlight = false

    /// 共享数据指纹的缓存：bundle 里的共享数据在进程生命周期内不会变，
    /// 而 38MB 数据算一次要几百毫秒（Release）/ 数秒（Debug），
    /// `needsDeployment()` 在启动与 UI 刷新中会被反复调用。
    private let fingerprintLock = NSLock()
    private var cachedFingerprint: String?

    private static let workQueue = DispatchQueue(label: "com.my15sir.mytrime.deploy",
                                                 qos: .userInitiated)

    public init(engine: RimeEngine,
                paths: RimePaths,
                sharedDataDir: URL,
                appVersion: String,
                appBuild: String,
                fileManager: FileManager = .default,
                synchronizer: StagingSynchronizer = StagingSynchronizer()) {
        self.engine = engine
        self.paths = paths
        self.sharedDataDir = sharedDataDir
        self.appVersion = appVersion
        self.appBuild = appBuild
        self.fileManager = fileManager
        self.synchronizer = synchronizer
    }

    // MARK: - 状态

    /// 版本戳缺失或与当前 App / 共享数据 / librime 版本不匹配时需要部署。
    ///
    /// 共享数据读不出来时保守返回 `true`（宁可多部署一次，也不要让键盘
    /// 读到与共享数据不一致的旧 `.bin`）。
    public func needsDeployment() -> Bool {
        do {
            return try !isDeploymentCurrent()
        } catch {
            return true
        }
    }

    /// 与 ``needsDeployment()`` 相同，但把指纹计算错误抛出来。
    public func isDeploymentCurrent() throws -> Bool {
        let expected = try expectedStamp()
        return synchronizer.isDeploymentCurrent(paths: paths, expected: expected)
    }

    /// 当前 App Group 里的版本戳（没有或损坏时为 nil）。
    public func currentStamp() -> DeploymentStamp? {
        synchronizer.readStamp(paths: paths)
    }

    /// 按当前 App 版本 + 共享数据 + librime 版本构造“期望的版本戳”。
    public func expectedStamp() throws -> DeploymentStamp {
        DeploymentStamp(appVersion: appVersion,
                        appBuild: appBuild,
                        dataFingerprint: try dataFingerprint(),
                        librimeVersion: engine.librimeVersion)
    }

    /// 共享数据指纹（带缓存）。
    public func dataFingerprint() throws -> String {
        fingerprintLock.lock()
        let cached = cachedFingerprint
        fingerprintLock.unlock()
        if let cached {
            return cached
        }
        let value = try DeploymentStamp.fingerprint(sharedDataDir: sharedDataDir)
        fingerprintLock.lock()
        cachedFingerprint = value
        fingerprintLock.unlock()
        return value
    }

    // MARK: - 部署

    /// 初始化引擎（不部署）。
    ///
    /// `setup()` 进程内只生效一次，而且主 App 的会话必须与部署共用同一个
    /// `user_data_dir`（staging）。因此**即使不需要部署也要调一次**：
    /// 否则 librime 从未初始化，``RimeEngine/schemaList()`` 只会返回空列表。
    ///
    /// - Returns: 生效的 `user_data_dir` 是否就是 staging 目录。
    @discardableResult
    public func prepareEngine() -> Bool {
        let stagingUserDataDir = paths.stagingRimeDir.path
        engine.setup(sharedDataDir: sharedDataDir.path, userDataDir: stagingUserDataDir)
        return engine.configuredUserDataDir == stagingUserDataDir
    }

    /// 部署（异步入口，内部在后台队列上执行，不占用调用方 actor）。
    ///
    /// - Parameter timeout: 编译阶段超时，超时抛 ``RimeDeployerError/timeout(seconds:)``。
    ///   注意 librime 的部署线程无法取消，超时后进程内仍可能在后台继续编译。
    public func deploy(timeout: TimeInterval = RimeDeployer.defaultTimeout) async throws -> DeploymentStamp {
        try await withCheckedThrowingContinuation { continuation in
            RimeDeployer.workQueue.async {
                do {
                    continuation.resume(returning: try self.deploySynchronously(timeout: timeout))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// 同步部署（供后台队列与测试使用；不要在 main 线程直接调用）。
    ///
    /// 失败时 App Group 保持原状（见 ``StagingSynchronizer/commit(paths:stamp:)``）。
    public func deploySynchronously(timeout: TimeInterval = RimeDeployer.defaultTimeout) throws -> DeploymentStamp {
        stateLock.lock()
        guard !isDeploying, !engineDeployInFlight else {
            stateLock.unlock()
            throw RimeDeployerError.stepFailed(stage: "deploy",
                                               underlying: DeployInProgressError())
        }
        isDeploying = true
        stateLock.unlock()
        defer {
            stateLock.lock()
            isDeploying = false
            stateLock.unlock()
        }

        try validateSharedData()

        // 1. 重建 staging 并带上用户可编辑的文件（不含 build/）。
        do {
            try synchronizer.prepareStaging(paths: paths)
        } catch {
            throw RimeDeployerError.stepFailed(stage: "prepareStaging", underlying: error)
        }

        // 2. setup 只能一次；生效目录必须是 staging，否则产物会落到别处。
        if !prepareEngine() {
            throw RimeDeployerError.engineAlreadyConfigured(userDataDir: engine.configuredUserDataDir)
        }

        // 3. fullCheck 部署（后台线程 + 超时）。
        guard try runDeployment(fullCheck: true, timeout: timeout) else {
            throw RimeDeployerError.deployRejected(fullCheck: true)
        }

        // 4. 校验产物：编译成功但没生成 *.schema.yaml 说明数据有问题。
        let missing = RimeDeployer.requiredBuildArtifacts.filter { name in
            !fileManager.fileExists(atPath: paths.stagingBuildDir.appendingPathComponent(name).path)
        }
        guard missing.isEmpty else {
            throw RimeDeployerError.missingBuildArtifacts(missing)
        }

        // 5. 原子替换 + 版本戳。
        let stamp = DeploymentStamp(appVersion: appVersion,
                                    appBuild: appBuild,
                                    dataFingerprint: try dataFingerprint(),
                                    librimeVersion: engine.librimeVersion)
        do {
            try synchronizer.commit(paths: paths, stamp: stamp)
        } catch {
            throw RimeDeployerError.stepFailed(stage: "commit", underlying: error)
        }
        return stamp
    }

    // MARK: - 内部实现

    private func validateSharedData() throws {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: sharedDataDir.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            throw RimeDeployerError.missingSharedData(sharedDataDir)
        }
    }

    /// 在后台线程跑 `start_maintenance` + `join`，超时抛错。
    ///
    /// 不能直接用 `Task` + `Task.sleep`：`engine.deploy` 是同步阻塞调用，
    /// 且 librime 的部署线程无法取消，用信号量最直白。
    private func runDeployment(fullCheck: Bool, timeout: TimeInterval) throws -> Bool {
        let semaphore = DispatchSemaphore(value: 0)
        let outcome = DeploymentOutcome()
        stateLock.lock()
        engineDeployInFlight = true
        stateLock.unlock()
        DispatchQueue.global(qos: .userInitiated).async {
            outcome.store(self.engine.deploy(fullCheck: fullCheck))
            self.stateLock.lock()
            self.engineDeployInFlight = false
            self.stateLock.unlock()
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + timeout) == .timedOut {
            throw RimeDeployerError.timeout(seconds: timeout)
        }
        return outcome.load() ?? false
    }
}

/// 并发调用 `deploy` 时的错误。
struct DeployInProgressError: Error, CustomStringConvertible {
    var description: String { "已有部署在进行中" }
}

/// 后台部署线程与调用方之间传递结果。
private final class DeploymentOutcome: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Bool?

    func store(_ newValue: Bool) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func load() -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
