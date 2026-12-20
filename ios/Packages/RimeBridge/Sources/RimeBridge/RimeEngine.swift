// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// librime 1.18.0（含 lua / octagram / predict 插件）的 Swift 封装。
//
// 设计要点：
// * 所有 rime_* 调用都在同一个串行 DispatchQueue 上执行，librime 的 session 与
//   API 表都不是线程安全的，串行化是最低成本的正确做法。
// * 通过 rime_get_api() 函数表调用，不直接引用 rime_* 自由函数（那些是
//   RIME_DEPRECATED 包装）。
// * setup 进程内只执行一次（librime 的 setup 会初始化日志与 deployer）。

import Dispatch
import Foundation

// 让使用方（App / 键盘扩展 / 测试）直接拿到 RimeSessionId 等 C 类型。
@_exported import CRime

// MARK: - 值类型

/// 单个候选词。
public struct RimeCandidateItem: Hashable, Sendable {
    public let text: String
    public let comment: String

    public init(text: String, comment: String = "") {
        self.text = text
        self.comment = comment
    }
}

/// schema_list 的一项。
public struct RimeSchemaInfo: Hashable, Sendable {
    public let schemaId: String
    public let name: String

    public init(schemaId: String, name: String) {
        self.schemaId = schemaId
        self.name = name
    }
}

/// schema 配置里的一个二态开关（`switches/@N` 的 name 与 states/@0、states/@1）。
public struct RimeSwitchInfo: Hashable, Sendable {
    public let name: String
    public let states: [String]

    public init(name: String, states: [String]) {
        self.name = name
        self.states = states
    }
}

/// 一次 get_context 的快照。
public struct RimeContextSnapshot: Equatable, Sendable {
    /// 组字串（已按 preedit_format 格式化）。
    public let preedit: String
    /// 光标位置，按 preedit 的字符数计。
    public let cursorPos: Int
    /// 候选列表。优先来自 candidate_list_* 迭代器（全量列表），
    /// 迭代器不可用时退化为当前页候选。
    public let candidates: [RimeCandidateItem]
    /// 当前页码，从 0 开始。
    public let pageNo: Int
    public let isLastPage: Bool
    /// 当前页内高亮的候选下标。
    public let highlightedIndex: Int
    /// 选择键（如 ["1", "2", ...] 或 ["a", "s", ...]）。
    public let selectKeys: [String]

    public init(preedit: String,
                cursorPos: Int,
                candidates: [RimeCandidateItem],
                pageNo: Int,
                isLastPage: Bool,
                highlightedIndex: Int,
                selectKeys: [String]) {
        self.preedit = preedit
        self.cursorPos = cursorPos
        self.candidates = candidates
        self.pageNo = pageNo
        self.isLastPage = isLastPage
        self.highlightedIndex = highlightedIndex
        self.selectKeys = selectKeys
    }
}

// MARK: - 引擎

public final class RimeEngine {

    // MARK: 常量

    public static let distributionName = "MyTrime"
    public static let distributionCodeName = "mytrime"
    public static let appName = "rime.mytrime"

    /// 只记录 ERROR 及以上，避免输入法在用户设备上刷日志。
    public static let minLogLevel: Int32 = 2

    // MARK: 进程级状态

    private static let setupLock = NSLock()
    private static var didSetup = false
    /// `setup()` 实际生效的 `user_data_dir`（进程级，与 `didSetup` 同锁保护）。
    private static var setupUserDataDir: String?

    // MARK: 实例状态

    private let api: UnsafeMutablePointer<RimeApi>
    private let queue: DispatchQueue

    /// `setup()` 实际生效的 `user_data_dir`。
    ///
    /// `setup()` 进程内只生效一次，因此调用方（键盘 / 主 App / 测试）必须确认
    /// 生效的目录就是自己的 `user_data_dir`，否则用户词库会落到别处。
    /// librime 的 setup 是**进程级**的，所以这里返回进程级状态：任何实例
    /// （包括 setup 被跳过的后建实例）读到的都是真正生效的目录；未 setup 为 nil。
    public var configuredUserDataDir: String? {
        RimeEngine.setupLock.lock()
        defer { RimeEngine.setupLock.unlock() }
        return RimeEngine.setupUserDataDir
    }

    /// librime 版本串，例如 "1.18.0"。
    public let librimeVersion: String

    /// - Parameter label: 串行队列标签，便于 Instruments 区分。
    /// - Returns: `rime_get_api()` 返回空时返回 nil（理论上不会发生）。
    public init?(label: String = "com.my15sir.mytrime.rime") {
        guard let api = rime_get_api() else {
            return nil
        }
        self.api = api
        self.queue = DispatchQueue(label: label, qos: .userInitiated)
        if let getVersion = api.pointee.get_version, let version = getVersion() {
            self.librimeVersion = String(cString: version)
        } else {
            self.librimeVersion = "unknown"
        }
    }

    // MARK: setup / deploy

    /// 初始化 librime。进程内只生效一次：后续调用（含不同目录）直接返回。
    ///
    /// - Parameters:
    ///   - sharedDataDir: 共享数据目录（*.yaml / *.dict.yaml / opencc 数据）。
    ///   - userDataDir: 用户数据目录（用户词库、*.custom.yaml）。
    ///   - prebuiltDataDir: 预编译词库目录（默认 `<shared>/build`）；P8 预编译模式下
    ///     由构建期生成并随 IPA 打包。
    ///   - stagingDir: 部署暂存目录（默认 `<user>/build`）；预编译模式下与
    ///     `prebuiltDataDir` 指向同一目录，librime 的 deployed resolver 优先读它。
    public func setup(sharedDataDir: String,
                      userDataDir: String,
                      prebuiltDataDir: String? = nil,
                      stagingDir: String? = nil) {
        queue.sync {
            RimeEngine.setupLock.lock()
            defer { RimeEngine.setupLock.unlock() }
            guard !RimeEngine.didSetup else { return }

            // 静态链接下插件 TU 可能被裁剪，先显式引用三个模块注册函数。
            mytrime_rime_require_modules()

            var traits = RimeTraits()
            traits.data_size = RimeEngine.structDataSize(RimeTraits.self)

            var owned: [UnsafeMutablePointer<CChar>] = []
            defer { owned.forEach { $0.deallocate() } }

            func cString(_ value: String) -> UnsafePointer<CChar>? {
                let pointer = RimeEngine.allocateCString(value)
                owned.append(pointer)
                return UnsafePointer(pointer)
            }

            traits.shared_data_dir = cString(sharedDataDir)
            traits.user_data_dir = cString(userDataDir)
            traits.distribution_name = cString(RimeEngine.distributionName)
            traits.distribution_code_name = cString(RimeEngine.distributionCodeName)
            traits.distribution_version = cString(RimeEngine.distributionVersion)
            traits.app_name = cString(RimeEngine.appName)
            // 合并插件时 librime 的 kDefaultModules 已含 "default" + RIME_EXTRA_MODULES，
            // 这里必须保持 NULL（见 rime/setup.cc 与 Android 的 rime_jni.cc）。
            traits.modules = nil
            traits.min_log_level = RimeEngine.minLogLevel
            // rime_api.h: "" 表示只写 stderr；NULL 会写临时目录里的文件。
            traits.log_dir = cString("")
            if let prebuiltDataDir {
                traits.prebuilt_data_dir = cString(prebuiltDataDir)
            } else {
                traits.prebuilt_data_dir = nil
            }
            if let stagingDir {
                traits.staging_dir = cString(stagingDir)
            } else {
                traits.staging_dir = nil
            }

            api.pointee.setup?(&traits)
            api.pointee.initialize?(&traits)

            RimeEngine.setupUserDataDir = userDataDir
            RimeEngine.didSetup = true
        }
    }

    /// 触发部署（编译 *.dict.yaml → build/*.bin）。
    ///
    /// 只有 `start_maintenance` 成功且确实进入维护模式时才 join，
    /// 避免在没有部署任务时白白阻塞。
    @discardableResult
    public func deploy(fullCheck: Bool = false) -> Bool {
        queue.sync { () -> Bool in
            guard let start = api.pointee.start_maintenance,
                  let isMaintenanceMode = api.pointee.is_maintenance_mode,
                  let join = api.pointee.join_maintenance_thread
            else {
                return false
            }
            guard start(fullCheck ? 1 : 0) != 0 else { return false }
            if isMaintenanceMode() != 0 {
                join()
            }
            return true
        }
    }

    // MARK: 模块

    /// 查询已注册的模块（lua / octagram / predict / default ...）。
    public func hasModule(_ name: String) -> Bool {
        queue.sync { () -> Bool in
            guard let findModule = api.pointee.find_module else { return false }
            return name.withCString { findModule($0) != nil }
        }
    }

    // MARK: 会话

    /// 创建会话，失败返回 nil（0 是无效 session id）。
    public func createSession() -> RimeSessionId? {
        queue.sync { () -> RimeSessionId? in
            guard let create = api.pointee.create_session else { return nil }
            let session = create()
            return session == 0 ? nil : session
        }
    }

    public func destroySession(_ session: RimeSessionId) {
        queue.sync {
            _ = api.pointee.destroy_session?(session)
        }
    }

    // MARK: 输入

    @discardableResult
    public func processKey(keycode: Int32, mask: Int32, session: RimeSessionId) -> Bool {
        queue.sync { () -> Bool in
            _processKey(keycode: keycode, mask: mask, session: session)
        }
    }

    /// 逐字符送入按键（ASCII 键码 + 无修饰），适合测试与简单脚本输入。
    @discardableResult
    public func inputString(_ text: String, session: RimeSessionId) -> Bool {
        queue.sync { () -> Bool in
            var accepted = false
            for byte in text.utf8 {
                accepted = _processKey(keycode: Int32(byte), mask: 0, session: session)
            }
            return accepted
        }
    }

    public func clearComposition(session: RimeSessionId) {
        queue.sync {
            _ = api.pointee.clear_composition?(session)
        }
    }

    /// 选中候选（下标相对整个候选列表）。
    @discardableResult
    public func selectCandidate(index: Int, session: RimeSessionId) -> Bool {
        queue.sync { () -> Bool in
            guard let select = api.pointee.select_candidate else { return false }
            return select(session, index) != 0
        }
    }

    // MARK: 输出

    /// 取出并清空提交串（上屏文本）。
    public func commitText(session: RimeSessionId) -> String? {
        queue.sync { () -> String? in
            var commit = RimeCommit()
            commit.data_size = RimeEngine.structDataSize(RimeCommit.self)
            guard let getCommit = api.pointee.get_commit,
                  getCommit(session, &commit) != 0
            else {
                return nil
            }
            defer { _ = api.pointee.free_commit?(&commit) }
            guard let text = commit.text else { return nil }
            return String(cString: text)
        }
    }

    /// 取当前组字状态与候选。
    ///
    /// - Parameter maxCandidates: 候选上限。注意 librime 的 menu 只含当前页
    ///   （page_size 个），要拿到完整列表必须走 candidate_list_* 迭代器。
    public func context(session: RimeSessionId,
                        maxCandidates: Int = 100) -> RimeContextSnapshot? {
        queue.sync { () -> RimeContextSnapshot? in
            guard maxCandidates > 0 else { return nil }

            var context = RimeContext()
            context.data_size = RimeEngine.structDataSize(RimeContext.self)
            guard let getContext = api.pointee.get_context,
                  getContext(session, &context) != 0
            else {
                return nil
            }
            defer { _ = api.pointee.free_context?(&context) }

            let preedit = context.composition.preedit.map { String(cString: $0) } ?? ""
            let menu = context.menu

            var candidates = _iterateCandidates(session: session, limit: maxCandidates)
            if candidates.isEmpty {
                candidates = _pageCandidates(from: menu, limit: maxCandidates)
            }

            return RimeContextSnapshot(
                preedit: preedit,
                cursorPos: Int(context.composition.cursor_pos),
                candidates: candidates,
                pageNo: Int(menu.page_no),
                isLastPage: menu.is_last_page != 0,
                highlightedIndex: Int(menu.highlighted_candidate_index),
                selectKeys: _selectKeys(from: context)
            )
        }
    }

    // MARK: 选项

    public func option(_ name: String, session: RimeSessionId) -> Bool {
        queue.sync { () -> Bool in
            guard let getOption = api.pointee.get_option else { return false }
            return name.withCString { getOption(session, $0) != 0 }
        }
    }

    public func setOption(_ name: String, value: Bool, session: RimeSessionId) {
        queue.sync {
            guard let setOption = api.pointee.set_option else { return }
            name.withCString { _ = setOption(session, $0, value ? 1 : 0) }
        }
    }

    // MARK: 方案

    public func schemaList() -> [RimeSchemaInfo] {
        queue.sync { () -> [RimeSchemaInfo] in
            var list = RimeSchemaList()
            guard let getSchemaList = api.pointee.get_schema_list,
                  getSchemaList(&list) != 0
            else {
                return []
            }
            defer { _ = api.pointee.free_schema_list?(&list) }
            guard let items = list.list else { return [] }

            var result: [RimeSchemaInfo] = []
            result.reserveCapacity(Int(list.size))
            for index in 0..<Int(list.size) {
                let item = items[index]
                let schemaId = item.schema_id.map { String(cString: $0) } ?? ""
                let name = item.name.map { String(cString: $0) } ?? ""
                result.append(RimeSchemaInfo(schemaId: schemaId, name: name))
            }
            return result
        }
    }

    /// 读取方案配置中的二态开关列表。
    ///
    /// 通过 `schema_open` 打开方案配置，遍历 `switches` 列表：只保留带
    /// `name` 且 `states` 恰有两项的条目；带 `options` 的多选组以及其它
    /// 结构直接跳过。
    public func schemaSwitches(schemaId: String) -> [RimeSwitchInfo] {
        queue.sync { () -> [RimeSwitchInfo] in
            guard let schemaOpen = api.pointee.schema_open,
                  let configClose = api.pointee.config_close,
                  let listSize = api.pointee.config_list_size,
                  let getString = api.pointee.config_get_string
            else {
                return []
            }
            var config = RimeConfig()
            let opened = schemaId.withCString { schemaOpen($0, &config) }
            guard opened != 0 else { return [] }
            defer { _ = configClose(&config) }

            func readString(_ key: String) -> String? {
                var buffer = [CChar](repeating: 0, count: 512)
                let ok = key.withCString { keyPointer -> Bool in
                    buffer.withUnsafeMutableBufferPointer { pointer -> Bool in
                        guard let base = pointer.baseAddress else { return false }
                        return getString(&config, keyPointer, base, pointer.count) != 0
                    }
                }
                guard ok else { return nil }
                return buffer.withUnsafeBufferPointer { pointer in
                    guard let base = pointer.baseAddress else { return "" }
                    return String(cString: base)
                }
            }

            let count = "switches".withCString { listSize(&config, $0) }
            guard count > 0 else { return [] }
            var result: [RimeSwitchInfo] = []
            for index in 0..<count {
                let prefix = "switches/@\(index)"
                let optionCount = "\(prefix)/options".withCString { listSize(&config, $0) }
                if optionCount > 0 {
                    continue
                }
                let stateCount = "\(prefix)/states".withCString { listSize(&config, $0) }
                guard stateCount == 2 else { continue }
                guard let name = readString("\(prefix)/name"), !name.isEmpty,
                      let off = readString("\(prefix)/states/@0"),
                      let on = readString("\(prefix)/states/@1")
                else {
                    continue
                }
                result.append(RimeSwitchInfo(name: name, states: [off, on]))
            }
            return result
        }
    }

    public func currentSchemaId(session: RimeSessionId) -> String? {
        queue.sync { () -> String? in
            guard let getCurrentSchema = api.pointee.get_current_schema else { return nil }
            var buffer = [CChar](repeating: 0, count: 256)
            let ok = buffer.withUnsafeMutableBufferPointer { pointer -> Bool in
                guard let base = pointer.baseAddress else { return false }
                return getCurrentSchema(session, base, pointer.count) != 0
            }
            guard ok else { return nil }
            return buffer.withUnsafeBufferPointer { pointer in
                guard let base = pointer.baseAddress else { return "" }
                return String(cString: base)
            }
        }
    }

    @discardableResult
    public func selectSchema(_ schemaId: String, session: RimeSessionId) -> Bool {
        queue.sync { () -> Bool in
            guard let selectSchema = api.pointee.select_schema else { return false }
            return schemaId.withCString { selectSchema(session, $0) != 0 }
        }
    }

    // MARK: - 内部实现（必须在 queue 上调用）

    private func _processKey(keycode: Int32, mask: Int32, session: RimeSessionId) -> Bool {
        guard let processKey = api.pointee.process_key else { return false }
        return processKey(session, keycode, mask) != 0
    }

    private func _iterateCandidates(session: RimeSessionId,
                                    limit: Int) -> [RimeCandidateItem] {
        guard let begin = api.pointee.candidate_list_begin,
              let next = api.pointee.candidate_list_next,
              let end = api.pointee.candidate_list_end
        else {
            return []
        }

        var iterator = RimeCandidateListIterator()
        guard begin(session, &iterator) != 0 else { return [] }
        defer { end(&iterator) }

        // begin 只把 index 置为 -1，每次 next 才前移并填充 candidate
        // （rime_api_impl.cc RimeCandidateListFromIndex / RimeCandidateListNext）。
        var items: [RimeCandidateItem] = []
        while items.count < limit, next(&iterator) != 0 {
            guard let text = iterator.candidate.text else { continue }
            let comment = iterator.candidate.comment.map { String(cString: $0) } ?? ""
            items.append(RimeCandidateItem(text: String(cString: text), comment: comment))
        }
        return items
    }

    /// 当前页候选（menu 只有 page_size 个，作为迭代器不可用时的兜底）。
    private func _pageCandidates(from menu: RimeMenu,
                                 limit: Int) -> [RimeCandidateItem] {
        guard let pointer = menu.candidates else { return [] }
        let count = min(Int(menu.num_candidates), limit)
        guard count > 0 else { return [] }

        var items: [RimeCandidateItem] = []
        items.reserveCapacity(count)
        for index in 0..<count {
            let item = pointer[index]
            guard let text = item.text else { continue }
            let comment = item.comment.map { String(cString: $0) } ?? ""
            items.append(RimeCandidateItem(text: String(cString: text), comment: comment))
        }
        return items
    }

    /// select_labels 是长度 = menu.page_size 的数组（不是 NULL 结尾，见
    /// rime_api_impl.cc:271-278），没有时退化为 menu.select_keys 的每个字符。
    private func _selectKeys(from context: RimeContext) -> [String] {
        if let labels = context.select_labels {
            let count = Int(context.menu.page_size)
            if count > 0 {
                var result: [String] = []
                result.reserveCapacity(count)
                for index in 0..<count {
                    guard let label = labels[index] else { break }
                    result.append(String(cString: label))
                }
                if !result.isEmpty {
                    return result
                }
            }
        }
        if let keys = context.menu.select_keys {
            return String(cString: keys).map { String($0) }
        }
        return []
    }

    // MARK: - 工具

    /// RIME_STRUCT_INIT 的等价物：sizeof(Type) - sizeof(int)。
    private static func structDataSize<T>(_ type: T.Type) -> Int32 {
        Int32(MemoryLayout<T>.size - MemoryLayout<Int32>.size)
    }

    /// 复制一份以 NUL 结尾的 C 字符串，调用方负责 `deallocate()`。
    private static func allocateCString(_ value: String) -> UnsafeMutablePointer<CChar> {
        let bytes = value.utf8CString
        let pointer = UnsafeMutablePointer<CChar>.allocate(capacity: bytes.count)
        for (index, byte) in bytes.enumerated() {
            pointer[index] = byte
        }
        return pointer
    }

    /// 供 setup 填 `distribution_version` 用；取不到时给一个合法串。
    public static var distributionVersion: String {
        let bundle = Bundle.main
        if let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            return short
        }
        return "0.0.0"
    }
}
