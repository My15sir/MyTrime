# 键盘内设置（0.5.0）实施计划

**目标：** 在键盘里直接修改工具栏、数字页符号键、字母键长按与手感，立即生效，不再改代码重装。

**架构：** `KeyboardSettings`（MyTrimeCore 纯值类型）只保存与默认值的差异，`KeyboardSettingsStore` 存成扩展沙盒里的 JSON。布局由 `KeyboardLayoutStore.applying(_:)` 在原始布局上叠加覆盖；`SettingsPanelView` 只负责展示与调用修改方法。

**技术栈：** Swift 5.9、UIKit、XCTest；核心逻辑在 Linux 上测，界面由 CI 模拟器测。

**需求来源：** 2027-01-01 对话中用户确认的范围表。执行方式：用户授权自查后直接实施，由主会话逐任务完成。

## 全局约束

- 入口：长按工具栏 `中/En`。该按钮不能隐藏，否则再也打不开设置。
- 设置存在键盘扩展自己的沙盒 `Application Support/MyTrime/settings.json`，不依赖 App Group 与完全访问。
- `中/En` 与方案键的文字随状态变化，不可改名。按钮文字最多 2 字，键位内容最多 20 字且为单行。
- 长按时间可选 0.2 / 0.3 / 0.4 / 0.5 秒，默认 0.3；震动默认开。
- 不做：增减按键、调整大小和位置、自由拖拽。
- 版本 0.5.0 (16)。0.4.8 安装包开始构建前不推送，避免取消它的 CI。

## 重点防护（需求没写明、但最容易出问题的输入）

1. 设置文件损坏、缺字段或含未来版本的未知按钮 → 能认的保留，其余用默认，键盘照常可用。（任务 1）
2. 两个 App 里的键盘实例先后改设置 → 改前先读文件，互不覆盖。（任务 1）
3. 隐藏大量按钮 → 左右分组随数量变化，`中/En` 始终可见。（任务 2）
4. 字母键上滑原本与长按相同 → 改长按时上滑同步；`d`、`v` 这类上滑另有用途的不动。（任务 1）
5. 剪贴板为空、多行、过长或未开完全访问 → 给出提示，不写入。（任务 1 校验，任务 3 提示）

## 任务 1：设置模型、存储与布局叠加（MyTrimeCore）

**文件：** 新建 `Settings/KeyboardSettings.swift`、`Settings/KeyboardSettingsStore.swift`；修改 `KeyboardLayout.swift`、`KeyboardLayoutStore.swift`、`InputController.swift`、`ClipboardStorage.swift`；测试 `KeyboardSettingsTests.swift`。

**产出接口：**
- `ToolbarEntry { action: ToolbarAction; title: String?; isHidden: Bool }`
- `KeyboardSettings { toolbar; numberKeys: [String: KeyOverride]; letterLongPress: [String: String]; longPressDelay: Double; isHapticsEnabled: Bool }`，`KeyOverride { tap: String?; longPress: String? }`；长按空串表示“无”，nil 表示默认
- `setHidden(_:for:)`、`setTitle(_:for:)`、`moveToolbarEntry(_:by:)`、`setTap(_:forNumberKey:)`、`setLongPress(_:forKey:)`
- `static func action(for:) -> KeyAction`：成对符号 → `.pair`，单个 ASCII → `.character`，其余 → `.text`
- `static func sanitize(_:maxLength:) -> String?`
- `KeyboardSettingsStore(fileURL:)`：`settings`、`reload()`、`update(_:) -> Bool`
- `KeyboardLayoutStore.applying(_:) -> KeyboardLayoutStore`、`InputController.applySettings(_:)`

- [x] 写测试：默认设置叠加后布局不变；点按/长按/无/成对覆盖；上滑同步规则；损坏与未知字段；往返读写；两实例互不覆盖；`中/En` 不可隐藏；排序边界；文字校验
- [x] 实现并跑 `swift test`

## 任务 2：工具栏与手感接入（MyTrimeCore + KeyboardUI）

**文件：** `ToolbarModel.swift`、`ToolbarView.swift`、`KeyView.swift`、`KeyboardView.swift`；测试 `ToolbarModelTests.swift`。

**产出接口：** `ToolbarModel(isAsciiMode:schemaShortName:entries:)`；`trailingCount = min(3, items.count / 2)`（默认 8 键仍为 5+3）；`ToolbarView.onOpenSettings`；`KeyboardView.longPressDelay` / `isHapticsEnabled`。

- [x] 写测试：隐藏、排序、改名（图标键改名后显示文字，读屏名不变）、1–8 键的分组数
- [x] 实现；按钮集合变化时重建按钮

## 任务 3：设置面板与宿主接入（KeyboardUI + 扩展 + 预览页）

**文件：** 新建 `SettingsPanelView.swift`；修改 `KeyboardPanel.swift`、`KeyboardViewController.swift`、`KeyboardPreviewView.swift`、`AppViewModel.swift`；UI 测试。

页面：首页 → 工具栏按钮 → 单个按钮（显示、上移、下移、文字）；首页 → 数字页符号键 → 单键（点按、长按）；首页 → 字母键长按；选择页为符号网格，含“从剪贴板填入 / 无 / 默认”。“恢复默认设置”需点两次。

- [x] UI 测试：长按 `中/En` 打开；隐藏表情键；把 `剪` 改成 `贴`；把 `+` 的长按改掉并实际打出；重启 App 后仍生效；恢复默认
- [x] 实现；扩展 `viewWillAppear` 时重新读取设置

## 任务 4：文档与发布

- [x] README、DEVELOPMENT_PLAN、版本号；本机全套检查；自查 diff
- [ ] 0.4.8 安装包开始构建后推送；CI 通过并看过截图后构建 0.5.0 安装包（不公开发布）

## 自查记录

- 范围表五项分别对应：工具栏 → 任务 1/2/3；数字页 → 1/3；字母长按 → 1/3；手感 → 1/2/3；恢复默认 → 1/3。
- “按钮全部隐藏后无法恢复”由 `中/En` 不可隐藏解决；“升级后新增按钮不出现”由读取时补齐缺失按钮解决。
