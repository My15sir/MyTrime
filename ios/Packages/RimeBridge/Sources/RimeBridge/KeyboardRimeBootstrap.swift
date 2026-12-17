// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// 键盘扩展专用的 librime 引导。
//
// 扩展进程的内存上限只有 48–77MB（见 ios/docs/RESEARCH.md §7），因此这里
// **只做三件事**：校验版本戳 → `setup()` → 建一个 session。绝不触发
// maintenance / deploy，也不做任何文件复制。

import Foundation
import MyTrimeCore

/// 引导失败原因（同时提供给用户看的中文说明）。
public enum KeyboardBootstrapFailure: Error, Equatable, Sendable, CustomStringConvertible {
    /// 宿主 App bundle 里没有 `RimeShared/`（构建产物不完整）。
    case missingSharedData(path: String)
    /// 拿不到 App Group 容器（未签名构建 / 缺 entitlement）。
    case appGroupUnavailable
    /// App Group 里没有版本戳：主 App 从未部署过。
    case notDeployed
    /// 版本戳与当前 App 构建不一致（用户升级了 App 但没打开过）。
    case staleDeployment(deployedAppBuild: String, currentAppBuild: String)
    /// librime 版本不一致（旧 build/*.bin 不能复用）。
    case librimeVersionMismatch(deployedVersion: String, currentVersion: String)
    /// `rime_get_api()` 返回空。
    case engineUnavailable
    /// `setup()` 已经在本进程里生效到别的目录（扩展里不该发生，防御性检查）。
    case userDataDirMismatch(actual: String?)
    /// `create_session` 失败。
    case sessionCreationFailed

    /// 候选栏上给用户看的提示。
    public var userMessage: String {
        switch self {
        case .missingSharedData:
            return "键盘数据缺失，请重新安装 MyTrime"
        case .appGroupUnavailable:
            return "请打开 MyTrime 完成部署"
        case .notDeployed, .staleDeployment, .librimeVersionMismatch:
            return "请打开 MyTrime 完成部署"
        case .engineUnavailable, .userDataDirMismatch, .sessionCreationFailed:
            return "词库加载失败，请重开键盘"
        }
    }

    public var description: String {
        switch self {
        case let .missingSharedData(path):
            return "找不到共享数据目录：\(path)"
        case .appGroupUnavailable:
            return "App Group 容器不可用"
        case .notDeployed:
            return "没有部署版本戳"
        case let .staleDeployment(deployed, current):
            return "部署版本过期：部署时 \(deployed)，当前 \(current)"
        case let .librimeVersionMismatch(deployed, current):
            return "librime 版本不一致：部署时 \(deployed)，当前 \(current)"
        case .engineUnavailable:
            return "rime_get_api() 返回空"
        case let .userDataDirMismatch(actual):
            return "setup() 已生效到别的 user_data_dir：\(actual ?? "nil")"
        case .sessionCreationFailed:
            return "create_session 失败"
        }
    }
}

/// 键盘扩展的 librime 引导：读戳校验 → `setup`（不 deploy）→ 建 session → 选方案。
///
/// 与主 App 的 ``RimeDeployer`` 分工明确：主 App 负责编译与落盘，扩展只读。
public struct KeyboardRimeBootstrap: @unchecked Sendable {

    /// 部署相关目录。
    public let paths: RimePaths
    /// 宿主 App bundle 里的 `RimeShared/`（扩展的 `shared_data_dir`）。
    public let sharedDataDir: URL
    /// 当前 App 的 `CFBundleVersion`。
    public let appBuild: String
    /// 要选中的方案；nil 时从 App Group 的 `UserDefaults` 读。
    public let selectedSchemaId: String?
    /// 读 `selectedSchemaId` 用的 `UserDefaults`（测试可注入）。
    public let userDefaults: UserDefaults?
    /// 版本戳读取器（默认走 ``StagingSynchronizer/readStamp(paths:)``）。
    private let readStamp: (RimePaths) -> DeploymentStamp?

    public init(paths: RimePaths,
                sharedDataDir: URL,
                appBuild: String,
                selectedSchemaId: String? = nil,
                userDefaults: UserDefaults? = nil,
                readStamp: ((RimePaths) -> DeploymentStamp?)? = nil) {
        self.paths = paths
        self.sharedDataDir = sharedDataDir
        self.appBuild = appBuild
        self.selectedSchemaId = selectedSchemaId
        self.userDefaults = userDefaults
        let synchronizer = StagingSynchronizer()
        self.readStamp = readStamp ?? { synchronizer.readStamp(paths: $0) }
    }

    // MARK: - 启动

    /// 校验并启动引擎。成功时返回可直接交给 `InputController` 的引擎。
    ///
    /// 失败时**不**降级到任何部署动作：扩展只负责把失败原因交给候选栏。
    public func start() -> Result<RimeInputEngine, KeyboardBootstrapFailure> {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: sharedDataDir.path, isDirectory: &isDirectory),
              isDirectory.boolValue
        else {
            return .failure(.missingSharedData(path: sharedDataDir.path))
        }

        guard let stamp = readStamp(paths) else {
            return .failure(.notDeployed)
        }
        guard stamp.appBuild == appBuild else {
            return .failure(.staleDeployment(deployedAppBuild: stamp.appBuild,
                                             currentAppBuild: appBuild))
        }
        guard let engine = RimeEngine() else {
            return .failure(.engineUnavailable)
        }
        guard stamp.librimeVersion == engine.librimeVersion else {
            return .failure(.librimeVersionMismatch(deployedVersion: stamp.librimeVersion,
                                                    currentVersion: engine.librimeVersion))
        }

        // setup 进程内只生效一次；扩展里是第一次，因此这里的目录就是最终目录。
        let userDataDir = paths.appGroupRimeDir.path
        engine.setup(sharedDataDir: sharedDataDir.path, userDataDir: userDataDir)
        guard engine.configuredUserDataDir == userDataDir else {
            return .failure(.userDataDirMismatch(actual: engine.configuredUserDataDir))
        }

        guard let inputEngine = RimeInputEngine(engine: engine,
                                                schemaId: resolvedSchemaId()) else {
            return .failure(.sessionCreationFailed)
        }
        return .success(inputEngine)
    }

    /// 选中方案：优先用注入值，其次 App Group 的 `UserDefaults`，最后用默认方案。
    public func resolvedSchemaId() -> String {
        if let selectedSchemaId, !selectedSchemaId.isEmpty {
            return selectedSchemaId
        }
        let defaults = userDefaults
            ?? AppGroupContainerResolver.resolve().makeUserDefaults()
        if let stored = defaults?.string(forKey: AppGroup.selectedSchemaIdKey), !stored.isEmpty {
            return stored
        }
        return AppGroup.defaultSchemaId
    }

    // MARK: - 扩展环境的路径约定

    /// 键盘扩展里 `shared_data_dir` 的位置。
    ///
    /// 扩展 bundle 位于 `MyTrime.app/PlugIns/MyTrimeKeyboard.appex`，
    /// `Bundle.main.bundleURL` 上溯两级就是 `MyTrime.app`。
    public static func extensionSharedDataDir(extensionBundleURL: URL,
                                              sharedDirectoryName: String = "RimeShared") -> URL {
        extensionBundleURL
            .deletingLastPathComponent()   // PlugIns
            .deletingLastPathComponent()   // MyTrime.app
            .appendingPathComponent(sharedDirectoryName, isDirectory: true)
    }

    /// 当前 App 的 `CFBundleVersion`（取不到时给 "0"，必然与版本戳不匹配，
    /// 从而走“请打开 MyTrime 完成部署”的降级路径）。
    public static func currentAppBuild(bundle: Bundle = .main) -> String {
        (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "0"
    }

    /// 扩展侧的一站式引导：App Group 与共享数据目录就绪后调用 ``start()``。
    ///
    /// 注意：`FileManager.containerURL(forSecurityApplicationGroupIdentifier:)`
    /// 只在 Darwin 上存在（swift-corelibs-foundation 没有），因此这一步放在
    /// 扩展的 `KeyboardViewController` 里，本包只保留可跨平台类型检查的部分。
    public static func forPaths(paths: RimePaths,
                                bundle: Bundle = .main,
                                selectedSchemaId: String? = nil) -> Result<RimeInputEngine, KeyboardBootstrapFailure> {
        let bootstrap = KeyboardRimeBootstrap(
            paths: paths,
            sharedDataDir: extensionSharedDataDir(extensionBundleURL: bundle.bundleURL),
            appBuild: currentAppBuild(bundle: bundle),
            selectedSchemaId: selectedSchemaId
        )
        return bootstrap.start()
    }
}
