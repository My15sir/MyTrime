// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// 两步部署的“落盘”部分：准备沙盒 staging、把编译产物原子替换进 App Group。
///
/// 设计目标（对应 `ios/docs/RESEARCH.md` §4.4 / §4.7 的 #303、#411、#653）：
///
/// 1. 部署期间**不碰** App Group 里扩展正在读的 `build/`；
/// 2. 替换 `build/` 只有两种结果：完整的新目录，或完整的旧目录，不会出现
///    半成品（`build.new` 先落地，再 rename 交换，最后删 `build.old`）；
/// 3. 任何一步失败都能恢复：旧 `build/` 保持原样，残留的 `build.new` /
///    `build.old` 在下次 commit 开始时被清理或还原。
///
/// `failureHook` 仅供测试注入故障，生产代码不传。
public struct StagingSynchronizer {

    /// commit 过程中的可注入故障点。
    public enum Stage: String, Sendable {
        /// staging 目录重建完成之后。
        case afterPrepareStaging
        /// `build.new` 复制完成之后。
        case afterCopyBuild
        /// 开始交换 `build/` 与 `build.new` 之前。
        case beforeBuildSwap
        /// 交换完成（新 build 已就位）之后。
        case afterBuildSwap
        /// 写版本戳之前。
        case beforeWriteStamp
        /// 版本戳写完之后。
        case afterWriteStamp
    }

    /// 故障注入钩子：在 `stage` 处抛出错误即可模拟部署中断。
    public typealias FailureHook = (Stage) throws -> Void

    private let fileManager: FileManager
    private let failureHook: FailureHook?

    public init(fileManager: FileManager = .default, failureHook: FailureHook? = nil) {
        self.fileManager = fileManager
        self.failureHook = failureHook
    }

    // MARK: - staging

    /// 重建 `<appSupport>/Rime.staging`，并把 App Group 里**用户可编辑**的文件带进去。
    ///
    /// 复制规则（白名单，其余一律不复制）：
    /// - `*.custom.yaml`：用户对方案的定制；
    /// - `*.userdb*`：用户词典（librime 的 leveldb 目录，可能是目录）；
    /// - `*.txt`：用户词典导出（`userdb.txt`）；
    /// - `installation.yaml`：安装 ID（决定 sync 目录名，必须沿用）。
    ///
    /// **不复制** `build/`：它正是本次部署要重新生成的产物，带进去会让
    /// `fullCheck` 之外的增量判断误以为无需编译。
    public func prepareStaging(paths: RimePaths) throws {
        let staging = paths.stagingRimeDir
        if fileManager.fileExists(atPath: staging.path) {
            try fileManager.removeItem(at: staging)
        }
        try createDirectory(staging)

        let source = paths.appGroupRimeDir
        if fileManager.fileExists(atPath: source.path) {
            for name in try fileManager.contentsOfDirectory(atPath: source.path).sorted()
            where StagingSynchronizer.shouldCarryOverToStaging(name) {
                try copyItem(source.appendingPathComponent(name),
                             staging.appendingPathComponent(name))
            }
        }
        try failureHook?(.afterPrepareStaging)
    }

    /// 是否应把该条目从 App Group 带进 staging。
    public static func shouldCarryOverToStaging(_ name: String) -> Bool {
        if name == "build" || name == "build.new" || name == "build.old" {
            return false
        }
        if name == RimePaths.stampFileName {
            return false
        }
        return isUserEditableConfig(name) || name.contains(".userdb") || name.hasSuffix(".txt")
    }

    /// 是否属于“部署后需要回写 App Group”的用户可编辑文件。
    public static func isUserEditableConfig(_ name: String) -> Bool {
        name.hasSuffix(".custom.yaml") || name == "installation.yaml"
    }

    // MARK: - commit

    /// 把 `staging/build` 原子替换进 `<group>/Rime/build`，回写用户可编辑文件，
    /// 最后写版本戳。
    ///
    /// 失败时保证 `appGroupBuildDir` 与调用前**逐字节一致**（旧目录被 rename
    /// 到 `build.old` 后再还原），并清理 `build.new`。
    public func commit(paths: RimePaths, stamp: DeploymentStamp) throws {
        let stagingBuild = paths.stagingBuildDir
        guard fileManager.fileExists(atPath: stagingBuild.path) else {
            throw StagingSynchronizerError.missingStagingBuild(stagingBuild)
        }

        let buildDir = paths.appGroupBuildDir
        let buildNew = paths.appGroupBuildNewDir
        let buildOld = paths.appGroupBuildOldDir

        try createDirectory(paths.appGroupRimeDir)
        // 清理上一次中断留下的 build.new / build.old。
        try recoverInterruptedCommit(paths: paths)

        var didSwap = false
        do {
            try copyItem(stagingBuild, buildNew)
            try failureHook?(.afterCopyBuild)
            try failureHook?(.beforeBuildSwap)

            if fileManager.fileExists(atPath: buildDir.path) {
                try fileManager.moveItem(at: buildDir, to: buildOld)
            }
            try fileManager.moveItem(at: buildNew, to: buildDir)
            didSwap = true
            try failureHook?(.afterBuildSwap)

            try writeBackUserEditableFiles(paths: paths)

            try failureHook?(.beforeWriteStamp)
            try writeStamp(stamp, to: paths.stampFile)
            try failureHook?(.afterWriteStamp)

            if fileManager.fileExists(atPath: buildOld.path) {
                try? fileManager.removeItem(at: buildOld)
            }
        } catch {
            rollback(paths: paths, didSwap: didSwap)
            throw error
        }
    }

    /// 清理/还原上次中断留下的中间目录。
    ///
    /// - `build.new` 存在：说明上次在复制或 rename 前中断，直接删；
    /// - `build.old` 存在且 `build` 不存在：说明上次在两次 rename 之间中断，
    ///   把 `build.old` 还原成 `build`；
    /// - `build.old` 存在且 `build` 也存在：说明上次在交换后中断，删 `build.old`。
    public func recoverInterruptedCommit(paths: RimePaths) throws {
        let buildDir = paths.appGroupBuildDir
        let buildNew = paths.appGroupBuildNewDir
        let buildOld = paths.appGroupBuildOldDir

        if fileManager.fileExists(atPath: buildNew.path) {
            try fileManager.removeItem(at: buildNew)
        }
        if fileManager.fileExists(atPath: buildOld.path) {
            if fileManager.fileExists(atPath: buildDir.path) {
                try fileManager.removeItem(at: buildOld)
            } else {
                try fileManager.moveItem(at: buildOld, to: buildDir)
            }
        }
    }

    // MARK: - 版本戳

    public func readStamp(paths: RimePaths) -> DeploymentStamp? {
        guard let data = try? Data(contentsOf: paths.stampFile) else { return nil }
        return try? DeploymentStamp(jsonData: data)
    }

    public func isDeploymentCurrent(paths: RimePaths, expected: DeploymentStamp) -> Bool {
        guard let current = readStamp(paths: paths) else { return false }
        return current.matches(expected)
    }

    /// 先写 `.tmp` 再替换，避免读到半个 JSON。
    private func writeStamp(_ stamp: DeploymentStamp, to url: URL) throws {
        let data = try stamp.jsonData()
        let temporary = url.deletingLastPathComponent()
            .appendingPathComponent(url.lastPathComponent + ".tmp")
        do {
            try data.write(to: temporary, options: .atomic)
            // rename(2) 在同一文件系统内原子替换已存在的目标；不用
            // FileManager.replaceItemAt：swift-corelibs-foundation 6.1 在 Linux 上
            // 替换已存在文件时会报 ENOENT（CI 实测）。
            if rename(temporary.path, url.path) != 0 {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw StagingSynchronizerError.stampWriteFailed(url, underlying: error)
        }
    }

    // MARK: - 内部实现

    /// 把 staging 里用户改过的配置回写 App Group（`build/` 已换成新产物）。
    private func writeBackUserEditableFiles(paths: RimePaths) throws {
        let staging = paths.stagingRimeDir
        guard fileManager.fileExists(atPath: staging.path) else { return }
        for name in try fileManager.contentsOfDirectory(atPath: staging.path).sorted()
        where StagingSynchronizer.isUserEditableConfig(name) {
            let source = staging.appendingPathComponent(name)
            let destination = paths.appGroupRimeDir.appendingPathComponent(name)
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try copyItem(source, destination)
        }
    }

    /// 失败回滚：新 build 撤掉，旧 build 还原，`build.new` 清掉。
    private func rollback(paths: RimePaths, didSwap: Bool) {
        let buildDir = paths.appGroupBuildDir
        let buildNew = paths.appGroupBuildNewDir
        let buildOld = paths.appGroupBuildOldDir

        if fileManager.fileExists(atPath: buildOld.path) {
            if didSwap || fileManager.fileExists(atPath: buildDir.path) {
                try? fileManager.removeItem(at: buildDir)
            }
            try? fileManager.moveItem(at: buildOld, to: buildDir)
        } else if didSwap, fileManager.fileExists(atPath: buildDir.path) {
            // 原本没有 build/，本次新建的也要撤掉，恢复“未部署”状态。
            try? fileManager.removeItem(at: buildDir)
        }
        if fileManager.fileExists(atPath: buildNew.path) {
            try? fileManager.removeItem(at: buildNew)
        }
    }

    private func createDirectory(_ url: URL) throws {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }

    private func copyItem(_ source: URL, _ destination: URL) throws {
        do {
            try fileManager.copyItem(at: source, to: destination)
        } catch {
            throw StagingSynchronizerError.copyFailed(source: source,
                                                      destination: destination,
                                                      underlying: error)
        }
    }
}

/// staging / commit 阶段的错误。
public enum StagingSynchronizerError: Error, CustomStringConvertible {
    case missingStagingBuild(URL)
    case copyFailed(source: URL, destination: URL, underlying: Error)
    case stampWriteFailed(URL, underlying: Error)

    public var description: String {
        switch self {
        case let .missingStagingBuild(url):
            return "staging 里没有部署产物：\(url.path)"
        case let .copyFailed(source, destination, underlying):
            return "复制失败：\(source.path) → \(destination.path)（\(underlying)）"
        case let .stampWriteFailed(url, underlying):
            return "写版本戳失败：\(url.path)（\(underlying)）"
        }
    }
}
