// SPDX-FileCopyrightText: 2026 MyTrime contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import XCTest
@testable import MyTrimeCore

final class KeyGestureModelTests: XCTestCase {

    private var qKey: Key {
        Key(id: "key.q",
            label: "q",
            symbolLabel: "1",
            action: .character("q"),
            gestures: [
                .longPress: .character("1"),
                .swipeUp: .character("1"),
            ])
    }

    private var kKey: Key {
        Key(id: "key.k",
            label: "k",
            symbolLabel: "\"\"",
            action: .character("k"),
            gestures: [
                .longPress: .pair("\"\""),
                .swipeUp: .pair("\"\""),
                .swipeLeft: .character("\""),
                .swipeRight: .character("\""),
            ])
    }

    private var backspaceKey: Key {
        Key(id: "key.backspace",
            label: "退格",
            action: .backspace,
            gestures: [.swipeLeft: .clear],
            isRepeatable: true)
    }

    private var spaceKey: Key {
        Key(id: "key.space",
            label: "空格",
            asciiLabel: "_______",
            symbolLabel: "中文",
            action: .space,
            gestures: [
                .longPress: .toggleAscii,
                .swipeLeft: .moveCursor(-1),
                .swipeRight: .moveCursor(1),
            ],
            slidesCursor: true)
    }

    private var shiftKey: Key {
        Key(id: "key.shift",
            label: "Shift",
            action: .shift,
            composingAction: .escape,
            composingLabel: "取消")
    }

    func testConstantsMatchAndroidDefaults() {
        XCTAssertEqual(KeyGestureModel.swipeThreshold, 20)
        XCTAssertEqual(KeyGestureModel.cursorStep, 8)
        XCTAssertEqual(KeyGestureModel.longPressDelay, 0.3)
        XCTAssertEqual(KeyGestureModel.repeatInterval, 0.03)
    }

    func testLongPressSuppressesClickAndSwipe() {
        var model = KeyGestureModel(key: qKey, isComposing: false)
        model.begin(x: 20, y: 20)

        let lpActions = model.longPressElapsed()
        XCTAssertEqual(lpActions, [.character("1")])
        XCTAssertEqual(model.previewAction, .character("1"))

        // 长按已触发后滑动与抬手均不再补发动作。
        XCTAssertEqual(model.move(x: 20, y: -20), [])
        XCTAssertEqual(model.longPressElapsed(), [])
        XCTAssertEqual(model.end(inside: true), [])
    }

    func testSwipeFiresOnRelease() {
        var model = KeyGestureModel(key: kKey, isComposing: false)
        model.begin(x: 20, y: 30)

        // 向上滑动超过 20pt，移动期间不触发，仅更新预览动作。
        XCTAssertEqual(model.move(x: 20, y: 5), [])
        XCTAssertEqual(model.previewAction, .pair("\"\""))

        // 滑动到键外抬手仍应触发已匹配的滑动动作。
        XCTAssertEqual(model.end(inside: false), [.pair("\"\"")])
    }

    func testSwipeBackIsClick() {
        var model = KeyGestureModel(key: qKey, isComposing: false)
        model.begin(x: 20, y: 30)

        XCTAssertEqual(model.move(x: 20, y: 5), [])
        XCTAssertEqual(model.previewAction, .character("1"))

        // 滑回阈值以内，恢复为点击。
        XCTAssertEqual(model.move(x: 20, y: 22), [])
        XCTAssertEqual(model.previewAction, .character("q"))
        XCTAssertEqual(model.end(inside: true), [.character("q")])
    }

    func testDirectionWithoutActionIsClick() {
        var model = KeyGestureModel(key: qKey, isComposing: false)
        model.begin(x: 20, y: 20)

        // q 键没有下划动作，预览和抬手均回落到点击。
        XCTAssertEqual(model.move(x: 20, y: 50), [])
        XCTAssertEqual(model.previewAction, .character("q"))
        XCTAssertEqual(model.end(inside: true), [.character("q")])
    }

    func testBackspaceSwipeLeftIsClear() {
        var model = KeyGestureModel(key: backspaceKey, isComposing: true)
        model.begin(x: 30, y: 20)

        XCTAssertEqual(model.move(x: 5, y: 20), [])
        XCTAssertEqual(model.previewAction, .clear)
        // 已进入左滑状态后，长按/连发不应误触发。
        XCTAssertEqual(model.longPressElapsed(), [])
        XCTAssertEqual(model.repeatTick(), [])
        XCTAssertEqual(model.end(inside: false), [.clear])
    }

    func testBackspaceRepeatsThenNoExtraDelete() {
        var model = KeyGestureModel(key: backspaceKey, isComposing: false)
        model.begin(x: 20, y: 20)

        // 退格在 0.3s 后触发首次连发，随后每次 tick 连发，抬手不再多删一次。
        XCTAssertEqual(model.longPressElapsed(), [.backspace])
        XCTAssertTrue(model.isRepeating)
        XCTAssertEqual(model.repeatTick(), [.backspace])
        XCTAssertEqual(model.repeatTick(), [.backspace])
        XCTAssertEqual(model.end(inside: true), [])
    }

    func testBackspaceTapFiresOnRelease() {
        var model = KeyGestureModel(key: backspaceKey, isComposing: false)
        model.begin(x: 20, y: 20)
        XCTAssertEqual(model.end(inside: true), [.backspace])
    }

    func testSpaceSlideMovesCursorWithoutSpace() {
        var model = KeyGestureModel(key: spaceKey, isComposing: false)
        model.begin(x: 100, y: 20)

        // 移动不足 20pt 不进入光标模式。
        XCTAssertEqual(model.move(x: 115, y: 20), [])
        XCTAssertFalse(model.isSlidingCursor)

        // 右移 36pt（总位移 36 / 8 = 4 次 +1）。
        let moves = model.move(x: 136, y: 20)
        XCTAssertTrue(model.isSlidingCursor)
        XCTAssertEqual(moves, [.moveCursor(1), .moveCursor(1), .moveCursor(1), .moveCursor(1)])

        // 抬手不输出空格。
        XCTAssertEqual(model.end(inside: true), [])
    }

    func testSpaceSlideIncrementalAndReverse() {
        var model = KeyGestureModel(key: spaceKey, isComposing: false)
        model.begin(x: 0, y: 0)

        var collected: [KeyAction] = []
        for x in stride(from: 4.0, through: 36.0, by: 4.0) {
            collected.append(contentsOf: model.move(x: x, y: 0))
        }
        XCTAssertEqual(collected, [.moveCursor(1), .moveCursor(1), .moveCursor(1), .moveCursor(1)])

        // 反向左滑 16pt（从 36 到 20，锚点在 32，位移 -12 → 1 次 -1）。
        XCTAssertEqual(model.move(x: 20, y: 0), [.moveCursor(-1)])
        XCTAssertEqual(model.end(inside: false), [])
    }

    func testSpaceLongPressTogglesAscii() {
        var model = KeyGestureModel(key: spaceKey, isComposing: false)
        model.begin(x: 50, y: 20)

        XCTAssertEqual(model.longPressElapsed(), [.toggleAscii])
        XCTAssertEqual(model.move(x: 90, y: 20), [])
        XCTAssertEqual(model.end(inside: true), [])
    }

    func testShiftWhileComposingIsEscape() {
        var composing = KeyGestureModel(key: shiftKey, isComposing: true)
        XCTAssertEqual(composing.previewAction, .escape)
        composing.begin(x: 10, y: 10)
        XCTAssertEqual(composing.end(inside: true), [.escape])

        var idle = KeyGestureModel(key: shiftKey, isComposing: false)
        XCTAssertEqual(idle.previewAction, .shift)
        idle.begin(x: 10, y: 10)
        XCTAssertEqual(idle.end(inside: true), [.shift])
    }

    func testReleaseOutsideDoesNothing() {
        var model = KeyGestureModel(key: qKey, isComposing: false)
        model.begin(x: 20, y: 20)
        XCTAssertEqual(model.end(inside: false), [])

        // 取消后后续抬手也不应触发任何动作。
        model.begin(x: 20, y: 20)
        model.cancel()
        XCTAssertEqual(model.end(inside: true), [])
    }

    /// 长按 Shift 锁定且抬手不再触发点击；组字中该键是“取消”，长按不锁定，抬手仍取消。
    func testShiftLongPressLocksUnlessComposing() {
        let key = Key(id: "key.shift", label: "Shift", action: .shift,
                      composingAction: .escape, composingLabel: "取消",
                      widthRatio: 13, gestures: [.longPress: .shiftLock])
        var idle = KeyGestureModel(key: key, isComposing: false)
        idle.begin(x: 10, y: 10)
        XCTAssertEqual(idle.longPressElapsed(), [.shiftLock])
        XCTAssertEqual(idle.end(inside: true), [])

        var composing = KeyGestureModel(key: key, isComposing: true)
        composing.begin(x: 10, y: 10)
        XCTAssertEqual(composing.longPressElapsed(), [])
        XCTAssertEqual(composing.end(inside: true), [.escape])
    }

    /// 双拇指连打：下一键按下时提前提交本键，之后抬手不重复触发。
    func testRolloverCommitsTextKeyOnce() {
        var model = KeyGestureModel(key: qKey)
        model.begin(x: 10, y: 10)
        XCTAssertEqual(model.commitForRollover(inside: true), [.character("q")])
        XCTAssertEqual(model.move(x: 10, y: -30), [])
        XCTAssertEqual(model.longPressElapsed(), [])
        XCTAssertEqual(model.end(inside: true), [])

        model.begin(x: 10, y: 10)
        _ = model.move(x: 10, y: -20)
        XCTAssertEqual(model.commitForRollover(inside: false), [.character("1")])

        var space = KeyGestureModel(key: spaceKey)
        space.begin(x: 10, y: 10)
        XCTAssertEqual(space.commitForRollover(inside: true), [.space])
    }

    /// 不产生文字的键、已滑出的键、已触发长按或光标滑动的键不提前提交。
    func testRolloverLeavesOtherGesturesAlone() {
        var shift = KeyGestureModel(key: shiftKey)
        shift.begin(x: 10, y: 10)
        XCTAssertEqual(shift.commitForRollover(inside: true), [])
        XCTAssertEqual(shift.end(inside: true), [.shift], "抬手仍应正常触发")

        var outside = KeyGestureModel(key: qKey)
        outside.begin(x: 10, y: 10)
        XCTAssertEqual(outside.commitForRollover(inside: false), [])

        var longPressed = KeyGestureModel(key: qKey)
        longPressed.begin(x: 10, y: 10)
        XCTAssertEqual(longPressed.longPressElapsed(), [.character("1")])
        XCTAssertEqual(longPressed.commitForRollover(inside: true), [])

        var sliding = KeyGestureModel(key: spaceKey)
        sliding.begin(x: 0, y: 0)
        _ = sliding.move(x: 30, y: 0)
        XCTAssertEqual(sliding.commitForRollover(inside: true), [])
        XCTAssertTrue(sliding.isSlidingCursor)
    }
}
