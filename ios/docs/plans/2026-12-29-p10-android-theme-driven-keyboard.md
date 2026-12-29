# P10 安卓主题驱动的 iOS 键盘 Implementation Plan

> **For agentic workers:** 本计划由本机 agy 分两次执行（P10a = Task 1–4，P10b = Task 5–8），主模型按 V1–V4 验收。Steps 用 `- [ ]` 跟踪。**不要 git commit / push**（主模型验收后提交）。

**Goal:** iOS 键盘的布局、键宽、手势、数字键盘与按键颜色改由安卓 `mytrime.trime.yaml` 生成，外观和打字操作与安卓 3.3.11-4 对齐，发布 0.4.0。

**Architecture:** `gen-keyboard-layouts.py` 在构建前把 `preset_keyboards` + `preset_keys` 解析成规范化的 `keyboard_layouts.json`；`MyTrimeCore` 解析 JSON 并执行动作（纯逻辑，Linux TDD）；`KeyboardUI` 只负责绘制与手势识别；剪贴板和选区操作由宿主完成。

**Tech Stack:** Python 3 + PyYAML、Swift 5 语言模式、UIKit、XCTest、XcodeGen、GitHub Actions。

**Spec:** 用户 2026-12-29 决定「以安卓为准，不加全拼」。行为依据：`app/src/main/assets/shared/mytrime.trime.yaml`，以及 `app/src/main/java/com/osfans/trime/ime/keyboard/` 的 `Keyboard.kt`、`GestureFrame.kt`、`KeyView.kt`、`Key.kt`、`KeyAction.kt`。

## Global Constraints

- 基线为 0.3.1：候选默认不含表情；符号与表情是两个独立面板，`showPanel(.symbols)` 只打开符号面板（用户 2026-12-29 要求，优先于安卓行为）。
- 方案仍只有小鹤双拼（默认）与虎码，**不打包 `PY_c`**；虎码反查仍为 `` ` `` + 小鹤双拼编码。
- 不改 `app/`、`app/src/main/assets/shared/`、子模块、`ios/Scripts/build-librime.sh`；不新增 entitlements；不依赖 App Group。
- 生成器遇到映射表之外的动作必须报错退出，不得静默丢弃。
- 几何：横向间隙 4、纵向间隙 6（安卓为 10，用户要求不加高、按键放大）、圆角 12、主字号 21、多字标签 15、副标签 10；键自带的 `key_text_size` / `symbol_text_size` 优先。无按键阴影。
- 手势取安卓默认值：滑动阈值 60px → 20pt；光标步长 24px → 8pt；长按 0.3s；连发间隔 0.03s。
- 高度全部保持不变：iPhone 竖屏 260（候选栏 44 + 键盘 216）、横屏 200、iPad 320/360。用户设备为 6.3 英寸 iPhone，2026-12-29 要求键盘不能太高、按键大一点。竖屏每行 54pt，按键高 48pt（0.3.1 为 43.5pt）。
- 默认参数表达式不得构造 `@MainActor` 类型；扩展禁用 `UIApplication.shared`；不臆造 API。
- 版本：`MARKETING_VERSION = 0.4.0`、`CURRENT_PROJECT_VERSION = 7`。

### 与安卓的有意差异

| 安卓 | iOS P10 | 原因 |
|---|---|---|
| 键盘高 262、纵向间隙 10 | 键盘高 216、纵向间隙 6 | 用户要求：小屏不加高，按键放大 |
| 无地球键 | 系统要求时在主键盘空格左侧插入，宽 10，空格 38 → 28 | iOS 要求可切换键盘；数字页不放，点「返回」即可 |
| `a` 上滑全选、`7` 长按全选 | `a` 上滑改为 `=`（同长按）；`7` 去掉长按 | iOS 无全选接口 |
| `letter` 键盘 | 不单独生成；`EN` 键 = 回主键盘并打开 `ascii_mode` | 与 `default` 只差逗号长按 |
| `.` 长按进入 `bqfh1` 子键盘 | 打开现有符号面板 | 表情子键盘与符号面板内容重复 |
| `Menu` 弹出方案选择 | 循环切换小鹤 / 虎码 | 只有两个方案；选择面板归 P11 |
| `Clear`（退格左滑） | 组字中清空编码；空闲时等同一次退格 | 避免误滑清掉整段文字 |
| 按键气泡、震动默认关 | 保持现有开启 | P11 提供开关 |
| 工具栏为设置/收起/计算/符号/剪贴板 | 保持 0.3.1 的 6 键（符号与表情分开） | 计算器与设置面板归 P11 |

## Review Focus

1. **组字中触发成对符号**（`k` 上滑 `""{Left}`）：先上屏首选，再插入一对符号，光标在中间，编码不残留。→ Task 3 `testPairWhileComposingCommitsFirst`。
2. **长按已触发后抬手或滑动**：只执行一次长按动作，不再补发点击。→ Task 5 `testLongPressSuppressesClickAndSwipe`。
3. **没有完全访问权限时滑出复制/剪切/粘贴**：不读写剪贴板、不删文字，给出提示。→ Task 4 `testNoAccessNeverTouchesPasteboardOrText`。
4. **`keyboard_layouts.json` 缺失或损坏**：回退到内置 26 键，仍可打字、可切换键盘。→ Task 2 `testCorruptJSONFallsBackToBuiltin`。
5. **深色配色缺少自定义色名**（`steam` 没有 `AAA`、`kgb` 等）：普通键用 P9 深色色板，不出现白底白字或透明键。→ Task 6 `testDarkSchemeMissingCustomColors`。

---

## 文件结构

| 文件 | 职责 | Task |
|---|---|---|
| `ios/Scripts/gen-keyboard-layouts.py`（新）、`ios/Scripts/tests/test_gen_keyboard_layouts.py`（新） | 主题 → JSON | 1 |
| `ios/MyTrimeKeyboard/Resources/keyboard_layouts.json`（新，提交进仓库） | 生成产物 | 1 |
| `MyTrimeCore/Keyboard/KeyAction.swift`（新，从 `KeyboardLayout.swift` 拆出） | 动作与手势类型 | 2 |
| `MyTrimeCore/Keyboard/KeyboardLayout.swift`（改）、`KeyboardLayoutStore.swift`（新） | 布局模型；JSON 解析与回退 | 2 |
| `MyTrimeCore/Input/InputController.swift`、`InputEngine.swift`、`TextOutputBuffer.swift`（改） | 执行新动作、光标移动 | 3 |
| `MyTrimeCore/Input/EditCommandExecutor.swift`（新） | 剪切/复制/粘贴规则 | 4 |
| `MyTrimeCore/Keyboard/KeyGestureRecognizerModel.swift`（新） | 手势状态机 | 5 |
| `ios/Scripts/gen-color-schemes.py`、`MyTrimeCore/Theme/*`、`KeyboardUI/KeyboardTheme.swift`（改） | 自定义色名 | 6 |
| `KeyboardUI/KeyView.swift`（新，从 `KeyboardView.swift` 拆出）、`KeyboardView.swift`、`KeyboardPanel.swift`（改） | 绘制、手势接线、面板动作 | 7 |
| `KeyboardViewController.swift`、`KeyboardPreviewView.swift`、`project.yml`、`ios-ci.yml`、UI 测试、README（改） | 装配、输入框类型、发布 | 8 |

路径前缀与 P9 相同：`ios/Packages/<包>/Sources/<包>/…`，测试在 `ios/Packages/MyTrimeCore/Tests/MyTrimeCoreTests/`。

---

# P10a（agy 第一次执行）：数据与逻辑

### Task 1: 布局生成器

**Interfaces:**
- Produces: `python3 -I ios/Scripts/gen-keyboard-layouts.py [--yaml PATH] [--output PATH]`，输出逐字节稳定（缩进 2、键排序、结尾换行）。
- JSON：`{"schema_version":1,"generated_from":…,"keyboards":{"default":K,"number":K}}`；`K = {"rows":[{"items":[I…]}]}`；`I` 为 `{"spacer":宽}` 或按键 `{id,label,ascii_label?,symbol_label?,width,action,composing_action?,composing_label?,gestures:{long_press?,swipe_up?,swipe_down?,swipe_left?,swipe_right?},text_size?,symbol_size?,colors:{back?,text?,symbol?,hilited_back?,hilited_text?},repeatable?,slide_cursor?}`。
- 动作 JSON：`{"type":T,"value":V?}`。

规则：
- 分行同 `Keyboard.kt`：累计宽度加当前项超过 100 即换行；没有 `click` 的项是留白；键宽缺省取键盘 `width`。
- `symbol_label` = 长按动作的标签（`Key.symbolLabel`）；`label` 优先取键自身，否则取 `preset_keys`；`ascii_label` = 点击动作自身的标签，仅在与 `label` 不同时输出。

动作映射（完整）：

| 安卓 | `type` / `value` |
|---|---|
| 单个可打印字符（含数字） | `character` / 该字符 |
| 含 `{Left}` 的串，如 `""{Left}` | `pair` / 去掉 `{Left}` 的文字 |
| `±`、`≠` 等非 ASCII 文字 | `text` / 原文 |
| `BackSpace`、`Return`、`space`、`space1`、`Shift_L`、`Escape`、`Clear` | `backspace`、`return`、`space`、`space`、`shift`、`escape`、`clear` |
| `Left`、`Right` | `cursor` / `-1`、`1` |
| `Date`、`Time` | `date` / 取自 `preset_keys` 的 `option`，保留首尾空格 |
| `Mode_switch` | `toggle_ascii` |
| `Keyboard_number`、`Keyboard_default` | `keyboard` / `number`、`default` |
| `Keyboard_defaulten` | `english` |
| `mytrime_symbols`、`Keyboard_bqrw` | `panel` / `symbols` |
| `clipboard_window` | `panel` / `clipboard` |
| `Menu` | `next_schema` |
| `Hide` | `dismiss` |
| `cut`、`copy`、`paste`、`paste_clip` | `edit` / `cut`、`copy`、`paste`、`paste` |
| `select_all` | 不支持：同键有非 `select_all` 长按时改用长按动作，否则去掉该手势 |

- id：字母数字 `key.<字符>`；`key.backspace`、`key.return`、`key.space`、`key.shift`、`key.comma`、`key.period`；`key.layout.number`、`key.layout.chinese`（返回）、`key.layout.english`（EN）；符号 `key.symbol.<identifierSuffix>`；成对符号 `key.pair.brace` / `key.pair.bracket` / `key.pair.paren`。同一键盘内 id 必须唯一，否则报错。

- [ ] **Step 1: 写失败测试**（`unittest`，对真实主题运行）

```python
def test_default_row_widths(self):   # 每行宽度和
    self.assertEqual([row_width(r) for r in kb("default")], [100, 95, 100, 100])
def test_number_is_4_rows_of_6(self):
    self.assertEqual([len(keys(r)) for r in kb("number")], [6, 6, 6, 6])
def test_k_gestures(self):
    g = key("default", "key.k")["gestures"]
    self.assertEqual(g["swipe_up"], {"type": "pair", "value": '""'})
    self.assertEqual(g["swipe_left"], {"type": "character", "value": '"'})
def test_select_all_replaced(self):
    self.assertEqual(key("default", "key.a")["gestures"]["swipe_up"], {"type": "character", "value": "="})
    self.assertNotIn("long_press", key("number", "key.7")["gestures"])
def test_date_option_keeps_spaces(self):
    self.assertEqual(key("default", "key.d")["gestures"]["long_press"], {"type": "date", "value": " yyyy-MM-dd "})
def test_shift_composing_is_escape(self):
    self.assertEqual(key("default", "key.shift")["composing_action"], {"type": "escape"})
def test_unknown_action_fails(self):     # 临时 yaml 把 q 的 click 改成 NoSuchAction → 退出码非 0，stderr 含该名字
def test_letter_drift_fails(self):       # letter 与 default 出现「逗号 long_click」以外的差异 → 退出码非 0
def test_output_is_deterministic(self):  # 连续两次输出逐字节相同，且等于仓库内的 JSON
```

- [ ] **Step 2:** `python3 -m unittest discover -s ios/Scripts/tests -v` → 失败（脚本不存在）。
- [ ] **Step 3:** 实现生成器并生成 `keyboard_layouts.json`。
- [ ] **Step 4:** 重跑 Step 2 → 全过。

### Task 2: 布局模型与加载

**Interfaces:**
- `enum KeyAction: Hashable, Sendable`：保留 `character(String)`、`backspace`、`space`、`return`、`shift`、`switchLayout(LayoutKind)`、`nextKeyboard`；新增 `text(String)`、`pair(String)`、`escape`、`clear`、`moveCursor(Int)`、`insertDate(format: String)`、`toggleAscii`、`switchToEnglish`、`showPanel(KeyboardPanelKind)`、`nextSchema`、`dismiss`、`edit(EditCommand)`。
- `enum KeyboardPanelKind: String { case symbols, clipboard }`；`enum EditCommand: String { case cut, copy, paste }`；`enum KeyGesture: String, CaseIterable { case longPress, swipeUp, swipeDown, swipeLeft, swipeRight }`。
- `enum LayoutKind: String { case chinese, number }`（对应 JSON 的 `default`、`number`；删除 `.english`、`.symbols` 及其布局代码）。
- `struct KeyColorRefs { back, text, symbol, hilitedBack, hilitedText: String? }`。
- `Key` 新增 `asciiLabel`、`symbolLabel`、`composingAction`、`composingLabel`、`gestures: [KeyGesture: KeyAction]`、`textSize`、`symbolSize`、`colors`、`isRepeatable`、`slidesCursor`；删除 `swipeUp`、`swipeUpLabel`；`widthRatio` 改用百分比。
- `KeyboardRow` 改为 `items: [KeyboardRowItem]`（`.key(Key)` / `.spacer(Double)`），保留 computed `keys`、`totalWidthRatio`（含留白）。
- `struct KeyboardLayoutStore { init(jsonData: Data) throws; static let builtin: KeyboardLayoutStore; static func load(bundle: Bundle) -> KeyboardLayoutStore; func layout(_ kind: LayoutKind, needsInputModeSwitchKey: Bool) -> KeyboardLayout }`；`load` 失败时返回 `builtin`（三行字母 + Shift、退格、数字切换、逗号、空格、句号、回车，以及 4×6 数字页，无附加手势）。

- [ ] **Step 1: 写失败测试**（`KeyboardLayoutStoreTests` 读仓库内 JSON；按新模型改写 `KeyboardLayoutTests`）

```swift
func testGlobeTakesWidthFromSpace() {
    let l = store.layout(.chinese, needsInputModeSwitchKey: true)
    XCTAssertEqual(l.key(id: "key.globe")?.widthRatio, 10)
    XCTAssertEqual(l.key(id: "key.space")?.widthRatio, 28)
    XCTAssertEqual(l.rows[3].totalWidthRatio, 100)
}
func testNoGlobeKeepsAndroidSpaceWidth()   // needs=false → 空格 38，无 key.globe
func testNumberLayoutHasNoGlobe()          // needs=true 的 .number 无 key.globe，有 key.layout.chinese
func testAllGesturesDecode()               // key.g：longPress/swipeUp == .showPanel(.symbols)，swipeDown == .dismiss
func testSpaceSlidesCursorAndBackspaceRepeats()
func testCorruptJSONFallsBackToBuiltin()   // init 抛错；builtin 有 26 个字母键且 needs=true 时有 key.globe
```

- [ ] **Step 2:** `swift test` 确认失败 → **Step 3:** 实现 → **Step 4:** `swift test` 全过。

### Task 3: InputController 执行新动作

**Interfaces:**
- `TextOutput` 新增 `func moveCursor(by offset: Int)`；`TextOutputBuffer.Effect` 新增 `case moveCursor(Int)`，保持与插入操作的先后顺序。
- `InputController.init` 新增 `layouts: KeyboardLayoutStore = .builtin`、`timeZone: TimeZone = .current`；`layout` 由 store 提供。
- `RimeKeycode` 新增 `left = 0xff51`、`right = 0xff53`。

行为：
- `character`：主键盘送 rime；Shift 激活且 `ascii_mode` 关时送大写键码（mask 0），用后 `.once` 复位；数字页直接上屏。
- `pair(s)`：组字中先 `commitCompositionPreferringFirstCandidate()`；主键盘逐字符送 rime，每个字符后若仍在组字（如 `[` 弹出候选）就取首选上屏；数字页直接插入；最后 `moveCursor(by: -1)`。
- `text`：等同 `insertLiteral`。`escape`：清空组字。`clear`：组字中清空，否则退格一次。
- `moveCursor`：组字中送 rime Left/Right，否则写入 output。
- `insertDate`：组字中先上屏首选，再按 `en_US_POSIX` 格式化 `now()` 插入。
- `toggleAscii`：组字中先上屏原始编码再切换（同 `handleSwitchCharset`）；工具栏 `toggleMode()` 走同一实现。
- `switchLayout(.number)`：组字中先上屏首选；`switchToEnglish`：回 `.chinese` 并打开 `ascii_mode`。
- `shift`：组字中视图派发 `composingAction`；空闲时中英文模式均可用，双击锁定保留。`rendersUppercase` 相应去掉 `asciiMode` 条件。
- `showPanel`、`nextSchema`、`dismiss`、`edit`、`nextKeyboard`：控制器忽略，由面板或宿主处理。

- [ ] **Step 1: 写失败测试**（`InputControllerP10Tests`）

```swift
func testPairInNumberLayout()               // .pair("()") → effects == [.insert("()"), .moveCursor(-1)]
func testPairWhileComposingCommitsFirst()   // "ni" 组字中 .pair("\"\"") → 首个 effect 为首选词，最后为 .moveCursor(-1)，isComposing == false
func testCursorGoesToRimeWhileComposing()   // 收到 0xff51；output 无 moveCursor
func testCursorMovesDocumentWhenIdle()      // effects == [.moveCursor(-1)]
func testDateUsesInjectedClock()            // " yyyy-MM-dd " → " 2026-12-29 "
func testClearIdleIsSingleBackspace()       // effects == [.deleteBackward]
func testClearComposingOnlyClearsCode()     // 无文本 effect，isComposing == false
func testShiftSendsUppercaseToRimeInChinese() // 收到 0x51，shift 复位为 .off
func testEnglishKeyFromNumber()             // layoutKind == .chinese && asciiMode == true
func testToggleAsciiCommitsRawCode()
```

- [ ] **Step 2–4:** 确认失败 → 实现 → `swift test` 全过；删除或改写依赖 `.english`、`.symbols`、`swipeUp` 的旧测试，报告逐条列出。
- [ ] **Step 5:** 在 `RimeBridgeTests/RimeInputEngineTests.swift` 新增 `testAndroidPairsWithRealEngine`：小鹤双拼中文模式下依次执行 `""`、`''`、`[]`、`()`，每次上屏两个字符、光标 −1 且不残留组字（macOS CI 运行）。

### Task 4: 剪切 / 复制 / 粘贴

**Interfaces:**
- `protocol EditHost: AnyObject { var selectedText: String? { get }; var pasteboardString: String? { get set }; func insertText(_:); func deleteBackward() }`
- `enum EditCommandExecutor { static func run(_ command: EditCommand, host: EditHost, hasFullAccess: Bool) -> String? }`，返回要显示的提示，成功为 nil。
- 文案：无权限 `需开启“允许完全访问”`；无选区 `请先选中文字`；剪贴板无文字 `剪贴板没有文字`。

- [ ] **Step 1: 写失败测试** `testNoAccessNeverTouchesPasteboardOrText`、`testCopyKeepsText`、`testCutCopiesThenDeletesSelection`、`testCopyWithoutSelection`、`testPasteInsertsText`、`testPasteEmptyPasteboard`。
- [ ] **Step 2–4:** 确认失败 → 实现 → 执行文末全部本地验证。

---

# P10b（agy 第二次执行）：界面与发布

### Task 5: 手势状态机

**Interfaces:**
- `struct KeyGestureModel { init(key: Key, isComposing: Bool); mutating func begin(x: Double, y: Double); mutating func move(x: Double, y: Double) -> [KeyAction]; mutating func longPressElapsed() -> [KeyAction]; mutating func repeatTick() -> [KeyAction]; mutating func end(inside: Bool) -> [KeyAction]; mutating func cancel(); var previewAction: KeyAction { get } }`
- 常量：`swipeThreshold = 20`、`cursorStep = 8`、`longPressDelay = 0.3`、`repeatInterval = 0.03`。

规则（同 `GestureFrame.kt`）：滑动方向取位移较大的轴，在抬手时触发；滑回阈值内视为点击；该方向没有动作时执行点击；长按到时立即触发，之后抬手不再触发；退格点击在抬手时触发，按住 0.3s 后连发；空格横滑超过 20pt 进入光标模式，每 8pt 一次 `moveCursor(±1)`，抬手不输出空格。`isComposing` 且有 `composingAction` 时点击改用它。

- [ ] **Step 1: 写失败测试** `testLongPressSuppressesClickAndSwipe`、`testSwipeFiresOnRelease`、`testSwipeBackIsClick`、`testDirectionWithoutActionIsClick`、`testBackspaceSwipeLeftIsClear`、`testBackspaceRepeatsThenNoExtraDelete`、`testSpaceSlideMovesCursorWithoutSpace`（右移 36pt → 4 次 `+1`）、`testSpaceLongPressTogglesAscii`、`testShiftWhileComposingIsEscape`、`testReleaseOutsideDoesNothing`。
- [ ] **Step 2–4:** 确认失败 → 实现 → `swift test` 全过。

### Task 6: 按键颜色

**Interfaces:**
- `color_schemes.json` 每套方案新增 `custom_colors`：只收录布局实际引用且该方案定义了的色名；`KeyboardColorScheme.customColors: [String: UInt32]`。
- `ThemeDerivation.keyColor(ref: String?, scheme: KeyboardColorScheme, defaultScheme: KeyboardColorScheme, standard: UInt32) -> UInt32`：依次取本方案的自定义色 → `ref` 为强调色时取 `default` 方案的值 → `standard`。
- 强调色：`bksb bksh bkst bkss hcb hch hct hcht hcs benter tenter bbs tbs`。`standard` 在派生深色时取 P9 深色色板。

- [ ] **Step 1: 写失败测试** `testDefaultBackspaceIsRed`（`0xFFE63549`）、`testDefaultReturnIsBlue`（`0xFF007DC7`）、`testDarkSchemeMissingCustomColors`（`steam` 的 `AAA` 取深色 `keyBack`，`bksb` 仍为红色）、`testEveryLayoutColorRefExistsInDefault`。
- [ ] **Step 2–4:** 确认失败 → 实现并重新生成 JSON → `swift test` 全过。

### Task 7: 绘制与接线

- `KeyboardView`：按 `rows.items` 的百分比排布，行宽基准固定 100（第二行右侧自然留 5）；末键距右边缘不足 1% 时延伸到边缘（同 `Keyboard.kt`，数字页每行合计 99.6）；间隙按 Global Constraints，在键格内各让一半；去掉原有上下 `verticalInset`，键格铺满整个键盘区；键格高 < 45 时（iPhone 横屏）纵向间隙降为 4、主字号降为 18；iPad 键盘内容最大宽度 900 并居中。
- `KeyView`：主标签居中，副标签水平居中贴顶；`asciiMode` 时用 `asciiLabel`，组字时用 `composingLabel`；颜色取自 Task 6；Shift 激活用 `on_key_*`；退格、地球、Shift 用现有 SF Symbols；触摸全部交给 `KeyGestureModel`；保留现有热区扩展与气泡，滑动时气泡显示目标动作。
- `KeyboardView.update(layout:shiftState:isAsciiMode:isComposing:)` 替换旧签名；仅标签变化时不重建按键。
- `KeyboardPanel`：`showPanel`、`nextSchema`、`dismiss` 复用现有工具栏方法；`edit` 转交 `onEditCommand: (@MainActor (EditCommand) -> String?)?`，返回的提示在候选栏显示 2 秒后恢复。

- [ ] **Step 1:** 实现；**Step 2:** 更新 stub，`typecheck.sh` 退出码 0；**Step 3:** `swift test` 无回归。

### Task 8: 宿主装配、CI 与 UI 测试

- 扩展与预览页：`KeyboardLayoutStore.load(bundle: .main)`；落盘 `moveCursor` 用 `adjustTextPosition(byCharacterOffset:)`（预览页改 `selectedTextRange`）；实现 `EditHost`。
- `KeyboardSizing` 与预览页 `panelHeight` 不改，保留 `testPhonePortrait260`。UI 测试新增 `testKeyHeightAtLeast47`：预览页 `key.q` 的 frame 高度 ≥ 47pt。
- 输入框类型：`enum InputFieldMode { case normal, ascii, number }` 与 `InputController.applyFieldMode(_:)`。`numberPad`、`decimalPad`、`phonePad`、`numbersAndPunctuation` → `.number`；`emailAddress`、`URL`、`asciiCapable` → `.ascii`；其余 `.normal`。仅在类型变化时应用；回到 `.normal` 时恢复之前的 `ascii_mode` 与主键盘。Linux 测试 `testFieldModeRestoresPreviousAscii`、`testSameFieldModeDoesNotOverrideUser`。
- `project.yml`：两个 target 都打包 `keyboard_layouts.json`；`ios-ci.yml`：运行新生成器与 Python 测试，把新 JSON 加入 `git diff --exit-code` 和 IPA 资源检查（本 Task 允许改该 workflow）。
- UI 测试：改写 `testEnglishAndNumberLayouts`、`testBacktickSwipeEntersReverseLookup`、`testTopRowPopupAboveKey`；新增 `testLongPressInsertsSymbol`（长按 `key.f` → 上屏 `；`）、`testPairLeavesCursorInside`（数字页 `key.pair.paren` 后点 `key.1` → `(1)`）、`testBackspaceSwipeLeftClearsComposition`、`testSpaceSlideMovesCursor`、`testSwipeDownOnGDismisses`；截图 25 主键盘浅色、26 主键盘深色、27 数字键盘、28 英文 Shift。
- README 功能概览、`DEVELOPMENT_PLAN.md` 追加 P10 备注（含上文差异表）；版本号改为 0.4.0 (7)。

- [ ] **Step 1:** Linux 可测部分先写失败测试 → **Step 2:** 实现 → **Step 3:** 执行全部本地验证。

---

## 本地验证（每次 agy 执行结束前全部执行，报告贴命令与输出末 30 行）

1. `python3 -m unittest discover -s ios/Scripts/tests -v` → OK。
2. `cd ios/Packages/MyTrimeCore && PATH=$HOME/.local/swift/swift-6.4.3-RELEASE-debian12/usr/bin:$PATH swift test 2>&1 | tail -30` → 0 failures。
3. `docker run --rm -v $PWD:/src -w /src/ios/Packages/MyTrimeCore swift:6.1 swift test --scratch-path /tmp/mt61 2>&1 | tail -15` → 0 failures。
4. `/root/work/mytrime-ios-driver/typecheck/typecheck.sh` → 退出码 0。P10a 会改动 `KeyAction` 等公共类型，P10a 结束时 KeyboardUI 需做最小适配以通过此项。
5. 重新运行三个 `gen-*.py` JSON 生成器 → JSON 无新增差异。
6. `git status --short`、`git diff --stat`；`git diff --name-only -- app` 必须为空。

## 只能在 CI 或真机验证

- **CI（主模型 V3/V4）**：真实引擎成对符号、UI 测试全过、截图 25–28 与安卓截图逐张对照、IPA 含 `keyboard_layouts.json`。
- **用户真机**：插入后立即移动光标在微信、备忘录、Safari 中是否可靠；260pt 高度下 48pt 按键是否够大；0.3s 长按是否误触；复制/剪切长选区是否完整；内存是否稳定。
