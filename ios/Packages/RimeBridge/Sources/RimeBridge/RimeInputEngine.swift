// SPDX-FileCopyrightText: 2026 MyTrime contributors
//
// SPDX-License-Identifier: GPL-3.0-or-later
//
// 把 librime 会话包装成 MyTrimeCore 的 `InputEngine`，让键盘状态机
// （`InputController`）与 UI 完全不知道 librime 的存在。

import Foundation
import MyTrimeCore

/// 基于 ``RimeEngine`` + 一个 session 的 `InputEngine` 实现。
///
/// 线程约定：所有方法都可以在任意线程调用——``RimeEngine`` 内部把每个
/// rime_* 调用都 `sync` 到自己的串行队列上。UI 侧（主线程）每次按键会有
/// 一次很短的阻塞，这是 librime 客户端的常规做法。
public final class RimeInputEngine: InputEngine, @unchecked Sendable {

    public let engine: RimeEngine
    public let session: RimeSessionId

    public var isAvailable: Bool { true }

    /// 直接使用已有会话（调用方负责销毁）。
    public init(engine: RimeEngine, session: RimeSessionId) {
        self.engine = engine
        self.session = session
    }

    /// 新建会话并（可选）切换方案。
    ///
    /// - Returns: `create_session` 失败时返回 nil。
    public convenience init?(engine: RimeEngine, schemaId: String? = nil) {
        guard let session = engine.createSession() else { return nil }
        self.init(engine: engine, session: session)
        if let schemaId, !schemaId.isEmpty {
            engine.selectSchema(schemaId, session: session)
        }
    }

    deinit {
        engine.destroySession(session)
    }

    // MARK: - InputEngine

    @discardableResult
    public func processKey(keycode: Int32, mask: Int32) -> Bool {
        engine.processKey(keycode: keycode, mask: mask, session: session)
    }

    @discardableResult
    public func selectCandidate(index: Int) -> Bool {
        engine.selectCandidate(index: index, session: session)
    }

    public func commitText() -> String? {
        engine.commitText(session: session)
    }

    public func clearComposition() {
        engine.clearComposition(session: session)
    }

    public func snapshot(limit: Int) -> InputSnapshot {
        guard let context = engine.context(session: session, maxCandidates: limit) else {
            return .empty
        }
        return InputSnapshot(
            preedit: context.preedit,
            candidates: context.candidates.map { InputCandidate(text: $0.text, comment: $0.comment) },
            highlightedIndex: context.highlightedIndex,
            isComposing: !context.preedit.isEmpty
        )
    }

    public func setOption(_ name: String, value: Bool) {
        engine.setOption(name, value: value, session: session)
    }

    public func option(_ name: String) -> Bool {
        engine.option(name, session: session)
    }

    public func switches() -> [SwitchInfo] {
        guard let schemaId = currentSchemaId() else { return [] }
        return engine.schemaSwitches(schemaId: schemaId).map { item in
            SwitchInfo(name: item.name,
                       states: item.states,
                       isOn: engine.option(item.name, session: session))
        }
    }

    public func schemaList() -> [SchemaInfo] {
        engine.schemaList().map { SchemaInfo(schemaId: $0.schemaId, name: $0.name) }
    }

    @discardableResult
    public func inputString(_ text: String) -> Bool {
        engine.inputString(text, session: session)
    }

    @discardableResult
    public func selectSchema(_ schemaId: String) -> Bool {
        engine.selectSchema(schemaId, session: session)
    }

    /// 当前方案 id（如 `double_pinyin_flypy`）。
    public func currentSchemaId() -> String? {
        engine.currentSchemaId(session: session)
    }
}
