# MyTrime iOS 开发方案

> 目标：在本仓库 `ios/` 下实现 MyTrime 的 iOS 版本（主 App + 键盘扩展），基于 librime，功能与 Android 版 `3.3.11-mytrime.4` 对齐。
> 分工：主模型（Claude）负责方案、评审、验收与推送；pi agent（deepseek-v4.1-flash）负责按阶段编写代码。
> 修订：v2（2026-12-14）已按 `RESEARCH.md` 的核查结论修订，修订项以【R#n】标注，对应调研报告“建议修订清单”编号。

## 1. 约束与事实

| 项 | 事实 | 影响 |
|---|---|---|
| 构建环境 | 本机 Linux，无 Xcode | iOS 编译/测试只在 GitHub Actions `macos-15` runner 上做；本机用 Linux Swift 工具链跑纯逻辑包测试 |
| CI 成本 | 私有仓库 macOS 分钟按 10 倍计费 | iOS CI 仅在 `ios/**` 变更时触发、并发取消、librime 产物强缓存 |
| 引擎版本 | Android 用 librime `33e7814`(1.17.0)；1.18.0（`1c0a468e`）含多项部署内存优化（#1274/#1272/#1203） | 【R#1】iOS 用 **librime 1.18.0**（独立子模块 `ios/third_party/librime`，不改动 Android）；插件用已被 `librime-xcframework 1.18.0-pack.0.0.0` 验证兼容的 commit（lua `6da5d6ce`、octagram `57d18b9f`、predict `920bd41e`，均为 Android 所用版本的后续提交）；自建 xcframework，不依赖第三方预编译二进制 |
| 数据 | `app/src/main/assets/shared/`（38MB：小鹤双拼、PY_c、虎码、symbols、emoji opencc、rime.lua） | 单一数据源，iOS 构建时直接引用，不复制进 `ios/` |
| 内存 | 键盘扩展内存上限随设备/系统浮动，公开资料约 48–77MB【R#20】 | 扩展内**不做任何 maintenance**；部署只在主 App；P5 真机记录实测峰值 |
| 签名 | 暂无 Apple 开发者证书配置 | CI 产出模拟器包 + 未签名 IPA（侧载自签）；证书就绪后再加签名流程 |
| 许可 | 上游 Trime 为 GPL-3.0 | iOS 代码同样 GPL-3.0-or-later，文件头加 SPDX |

## 2. 目录结构

```
ios/
├── project.yml                 # XcodeGen 工程定义（不手写 pbxproj）
├── Config/                     # Base.xcconfig：Bundle ID、App Group、版本号
├── MyTrime/                    # 主 App（SwiftUI）：启用引导、方案选择、部署、开关选项、关于
├── MyTrimeKeyboard/            # 键盘扩展（UIInputViewController + UIKit）
├── Packages/
│   ├── MyTrimeCore/            # 纯 Swift、无 UIKit，可在 Linux `swift test`
│   │                           #   计算器求值、配色/布局模型、按键事件映射、设置模型、共享路径
│   └── RimeBridge/             # ObjC++ 封装 librime C API → Swift `RimeEngine`/`RimeSession`
├── Scripts/
│   └── build-librime.sh        # 交叉编译 librime+deps+插件 → CRime.xcframework（iphoneos / iphonesimulator）
├── rime/                       # iOS CMake 超级工程（仿 app/src/main/jni/CMakeLists.txt）
├── third_party/librime/        # 子模块，librime 1.18.0
├── docs/                       # DEVELOPMENT_PLAN.md、RESEARCH.md
├── THIRD_PARTY_NOTICES.md      # 【R#21】
└── README.md
.github/workflows/ios-ci.yml
```

标识：Bundle ID `com.my15sir.mytrime`，扩展 `com.my15sir.mytrime.keyboard`，App Group `group.com.my15sir.mytrime`，最低系统 iOS 16。

## 3. 关键设计

### 3.1 引擎与数据流
- `RimeBridge`：ObjC++ 薄封装 `rime_api.h`（setup / initialize / start_maintenance / create_session / process_key / get_context / get_commit / select_candidate / get_option / set_option / get_schema_list / select_schema），Swift 侧以值类型返回 `RimeContext{preedit, candidates, page, highlighted}`。线程模型：单串行队列，所有 rime 调用在其上执行。
- 目录：`shared_data_dir` = App bundle 内 `RimeShared/`（只读，构建期由脚本从 `assets/shared` rsync 打包，含 `opencc/`；XcodeGen 的 folder reference 无法重命名目录且对 `../` 路径崩溃，故用脚本）【R#7】；`user_data_dir` = App Group 容器 `Rime/`（用户词典、`*.custom.yaml`、`build/*.bin`）。
- 部署【R#5】：只在主 App（首次启动、App 版本或数据版本变化、修改方案后）。两步法：先在主 App 沙盒 `Rime.staging/` 完成 `start_maintenance(full_check)` → 成功后原子替换 App Group 中的 `build/` 与配置 → 写入数据版本戳。部署期间 `isIdleTimerDisabled = true`，设超时，失败可重试且不污染扩展正在读的数据【R#13】。首次部署处理 `schema_list` 先有鸡还是先有蛋问题【R#18】。
- 扩展【R#6/#11/#12】：启动只做 `setup`+`initialize`（不 maintenance），比对数据版本戳，不一致则候选栏提示“打开 MyTrime 完成部署”；单 session；每次最多取 100 个候选；`didReceiveMemoryWarning` 中**不**重建引擎。
- 插件【R#4】：`BUILD_MERGED_PLUGINS` 时 CMake 生成 `RIME_EXTRA_MODULES`，默认模块列表已含 lua/octagram/predict，故 `RimeTraits.modules` 保持 NULL（与 Android `rime_jni.cc` 一致），仅调用 `rime_require_module_*` 防止静态链接时被裁剪；测试断言 `find_module("lua"/"octagram"/"predict")` 非空，且 `rime.lua` 日期过滤器生效。
- `setup` 幂等（进程内只调用一次）作为良好实践（1.17+ 已有 glog 重复初始化保护）。

### 3.2 librime iOS 构建
- 源码：librime 1.18.0（`ios/third_party/librime`，其 `deps/*` 提供 spdlog/leveldb/marisa/opencc/yaml-cpp；1.18.0 已用 spdlog 取代 glog）；插件位于 `ios/third_party/librime-{lua,octagram,predict}`；lua 源码（`librime-lua-deps`）与 snappy 复用 `app/src/main/jni/` 下子模块。
- 结构：`ios/rime/CMakeLists.txt` 仿照 Android `jni/CMakeLists.txt` 的超级工程（boost 1.89.0 CMake 源码包 + yaml-cpp + snappy + leveldb + marisa + OpenCC + librime + 合并插件），**不得**引入 `--hash-style/--build-id` 链接选项【R#2】。
- iOS 专项选项：日志不落盘（`RimeTraits.log_dir = ""` 仅输出 stderr，`min_log_level = 2`）【R#8，glog 相关项因 1.18.0 改用 spdlog 而不适用】；OpenCC 关闭数据生成与测试【R#7】；lua 定义 `LUA_USE_IOS`（iOS SDK 禁用 `system()`）并去掉 `LUA_USE_DLOPEN`【R#9】；交叉编译跳过插件 `tools/` 子目录【R#10】；只构建 `rime-static` 及其依赖。
- 打包：分别构建 `iphoneos/arm64`、`iphonesimulator/arm64+x86_64`，`libtool -static` 合并全部 `.a` 后 `xcodebuild -create-xcframework`。`APPLICATION_EXTENSION_API_ONLY=YES` 设在 Swift 包与扩展 target 上【R#3，作用域已修正】。
- 不需要 capnproto（已核查 librime 无此依赖）；不需要 host `rime_deployer`（部署在设备主 App 内完成）。
- 备选【R#14】：若自建受阻，临时使用 `ghostflyby/librime-xcframework`（BSD-3，`1.18.0-pack.0.0.0`，含 lua/octagram/predict，带 `build-metadata.json`），锁定版本与 SHA-256；不使用 Hamster 的预编译产物（不含 predict、来源仓库已 404）。
- 缓存：`actions/cache` key = 子模块 SHA + 脚本哈希，命中则跳过（目标：缓存命中后 iOS CI < 10 分钟）。

### 3.3 键盘 UI（UIKit，性能优先）
- 布局：中文 26 键 QWERTY（双拼/全拼/虎码共用）、英文 26 键、数字键盘、符号/表情合并面板（Tab 切换，数据来自 `symbols.yaml` 与 emoji）。
- 候选栏：横向滚动候选 + 展开网格；预编辑区显示 `preedit`；无输入时显示工具栏。
- 工具栏（对齐 Android `233e8499`）：方案/开关选项、符号表情面板、计算器、剪贴板、设置（跳转主 App），设置按钮置于末端。
- 交互：Shift/CapsLock、删除长按连删、空格（滑动移动光标为 P5 可选）、回车随 `returnKeyType`、地球键（`needsInputModeSwitchKey`）、按键气泡、触感反馈。
- 配色：构建期把 `mytrime.trime.yaml` 的 `preset_color_schemes` 转为 JSON（MyTrimeCore 解析模型），支持浅色/深色；按键文字按宽高自适应缩放（对齐 `KeyView` 改动）。
- 完全访问：`RequestsOpenAccess = true`（App Group 读写用户词典、剪贴板）；未授权时 `user_data_dir` 降级到扩展沙盒并提示【R#17】。
- 权限：扩展 entitlements 只申请 App Group【R#17】。
- 不使用 KeyboardKit【R#15】：10.0.0 起为闭源商业许可，与 GPL-3.0 不兼容；9.x 为 MIT 但已停更。可借鉴 Hamster（MIT）的实现思路，复用代码时保留其版权声明。
- 不兼容 Trime/Squirrel 布局 yaml，只复用 `preset_color_schemes` 配色【R#16】；若将来支持导入外部 YAML，必须先做 schema 校验。

### 3.4 计算器
- 把 `ArithmeticExpressionEvaluator.kt` 等价移植到 `MyTrimeCore/Calculator`，单元测试照搬 Android 用例；UI 在扩展内实现，含“返回键盘”按钮。

## 4. 验证制度（每项交付至少 3 次独立验证，任一失败即打回重做并从 V1 重新计数）

| 轮次 | 执行者 | 内容 |
|---|---|---|
| V1 自检 | pi | 本地 `swift build/test`、`bash -n`、YAML 语法检查、对照接口头文件自审；输出结果摘要 |
| V2 评审复跑 | 主模型 | 独立阅读 diff（正确性、内存/线程、许可证头、越界改动），在本机重新执行 V1 的全部命令并读回结果 |
| V3 CI 读回 | GitHub Actions | 推送后 macOS/iOS 模拟器真实构建与测试；读取 job 日志中的测试用例结果与 artifact 内容，而不是只看状态 |
| V4 业务读回 | 主模型（必要时用户） | 按阶段验收项做业务级确认：候选内容、截图、IPA 解包检查；P5 起需用户真机验证 |

调研阶段同样适用：pi 产出调研报告（V1）→ 主模型抽查报告中的仓库/文件/数字（V2）→ 用 `gh api` 二次核对关键结论（V3）。

## 5. 阶段与验收（每阶段：R0 调研结论 → pi 编码 → V1–V4 验证 → 推送 `feature/ios`）

| 阶段 | 内容 | 验收 |
|---|---|---|
| R0 调研 | GitHub 上 RIME 系 iOS 输入法对比（Hamster 等），产出 `ios/docs/RESEARCH.md` 并据此修订本方案 | 报告事实经主模型抽查核实 |
| P0 基建 | XcodeGen 工程骨架（App+Keyboard+MyTrimeCore）、`ios-ci.yml`、`commit-ci.yml` 排除 `ios/**` | CI 绿；模拟器 `.app` artifact 存在；Linux `swift test` 通过 |
| P1 引擎 | librime 1.18.0 子模块、`build-librime.sh` + 缓存、`RimeBridge` | 模拟器单测：PY_c 输入 `nihao` 候选含“你好”；三个插件模块可查到 |
| P2 数据 | 数据打包、沙盒两步部署、版本戳、主 App 部署/方案选择 | 模拟器单测：三方案各有候选；`riqi` 出当日日期候选（Lua 生效）；部署中断后重试可恢复 |
| P3 键盘 | 布局、候选栏、预编辑、配色、深色模式 | UI 测试：在宿主文本框经键盘输入得到“你好”；截图 artifact |
| P4 功能 | 工具栏、符号表情面板、计算器、剪贴板、开关选项 | 计算器单测全绿；UI 截图读回 |
| P5 交付 | 未签名 IPA、`ios/README.md`、`ios-v*` tag 发布 | Release 页存在 IPA，下载校验 |

### P3 实现备注（键盘）

落地时与本节前文不完全一致、需要后续注意的几点：

1. **跨隔离边界用 `TextOutputBuffer`**：`InputController` 是纯状态机（不绑线程、Linux 可测），它把 `insertText` / `deleteBackward` 记进缓冲区；宿主（扩展的 `KeyboardViewController`、预览页的 `KeyboardPreviewController`）在主线程 `drain()` 后落盘到 `textDocumentProxy` / `UITextField`。这样状态机不用碰 UIKit，也不需要为 `textDocumentProxy` 造协议。
2. **UI 不订阅 `InputController.onStateChange`**：那是非隔离回调，`@MainActor` 的 `KeyboardPanel` 里给它赋值会在 Swift 6 隔离检查下编译失败（P2 已踩过一次）。面板改为在每次 `handle` / `selectCandidate` 之后主动读 `controller.state` 刷新，宿主要感知状态时用 `panel.onStateChange`（`@MainActor` 闭包）。
3. **`color_schemes.json` 同时放进 App 与扩展两个 target 的资源**，而不是 `KeyboardUI` 的 `Bundle.module`：视图包里不放资源就不需要 `Bundle.module` 访问器，`KeyboardUI` 保持“纯代码”包，宿主自己 `Bundle.main` 读文件即可；两处各 ~17KB，代价可以忽略。
4. **UI 测试跑主 App 里的“键盘预览”页**，不是系统键盘：扩展要在系统设置里启用、还要跨进程驱动，模拟器上不稳定；预览页用同一套 `KeyboardView` / `CandidateBarView` / `InputController`，确定性可测。
5. **回车交给 rime**（主模型 V2 修正）：组字中回车送 `XK_Return`，由方案 editor 决定上屏内容（`express_editor` → `commit_composition`，`fluid_editor` → `commit_raw_input`，见 librime `gear/editor.cc`）；前端不从 preedit 反推原码（双拼 preedit 为全拼，部分选词后混有汉字）。

### P4 实现备注（工具栏 / 符号表情 / 计算器 / 剪贴板 / 选项）

1. **“设置”键是键盘内选项面板**（不是跳转主 App）：扩展里不能直接使用 `UIApplication.shared`（扩展 API 限制），也拿不到稳定的宿主跳转入口；P3 工具栏末端的设置键改为打开选项面板，列出当前方案 switches（`set_option`）与方案列表（`select_schema` 并写 App Group `selectedSchemaId`）。面板内另放“打开 MyTrime”按钮：主 App 在 `project.yml` 注册 `mytrime` URL scheme，扩展通过单一辅助函数 `openHostApp()` 在响应链上查找响应 `openURL:options:completionHandler:`（Swift 名为 `open(_:options:completionHandler:)`）的对象尽力打开（侧载非官方路径），失败时面板提示“请从主屏幕打开 MyTrime”。
2. **选项状态读取走 rime config API**：`RimeEngine.schemaSwitches(schemaId:)` 用 `schema_open` + `config_list_size("switches")` + `switches/@N/{name,states/@0,states/@1}` 只取二态开关；`options` 多选组不在本轮 UI 范围（跳过并记录）；Mock 引擎同步实现接口，Linux 也只测核心模型与控制器。
3. **符号/表情数据生成**：`gen-symbol-panels.py` 从 Android 共享 `mytrime.trime.yaml` 的 `liquid_keyboard.keyboards` 顺序生成 `symbol_panels.json`，不复制共享数据进 `ios/`；`SINGLE` 按键按 Unicode 字素簇拆（覆盖组合 emoji 与变体选择符），`HISTORY` 运行时最近 30 个去重置顶，`TABS` 忽略（面板本身是 Tab 容器），`symbollist` 映射点击把 `/code` 经 `inputString` 送 rime 后关闭面板。依据 `LiquidWindow.kt` 的 `triggerSymbolInput`：若 `ascii_mode`/`ascii_punct` 开启，输入前均临时关闭；输入后只恢复 `ascii_punct`，`ascii_mode` 保持关闭。其他类型按列表处理。脚本对未识别类型告警跳过并打印各面板条目数。
4. **符号点击的组字处理**：`LiquidWindow.kt` 中 `SYMBOL` 分支走 `triggerSymbolInput`（先 `clearComposition()` 再 `simulateKeySequence(symbol)`），其余类型直接 `service.commitText(this.text)`（Android `InputConnection.commitText` 会替换当前 composing 文本，并不显式先上屏首选）。本实现按需求约定：普通符号在中文组字中先提交首选候选再插入符号（`InputController.insertLiteral`），`/code` 型条目则与 Android 一致先 `clearComposition` 再送入 rime；工具栏在组字中本就隐藏，以上仅在面板打开后外部状态变化等边缘路径触发。
5. **计算器与 Android 对齐**：按键布局/表达式规则、自动补乘号、`=` 求值后数字重起/运算符续写、错误显示 `表达式错误` 与禁止上屏均照 `CalculatorUi.kt` / `CalculatorWindow.kt`；键盘内额外提供 `calc.commit` 按钮（与显示区长按）上屏，返回键标识 `calc.back`。
6. **剪贴板**：扩展仅在 `hasFullAccess` 时读 `UIPasteboard.general`，在 `viewWillAppear` / `textDidChange` 检查 `changeCount`；历史持久化路径为 App Group 容器下 `Rime/../clipboard.json`，不可用时不持久化。预览页**不读系统剪贴板**（避免 iOS 16+ 粘贴提示阻塞 UI 测试），改注入 `ClipboardHistory`，`-MyTrimeUITestClipboardSeed` 预置两条测试数据；无完全访问时面板显示授权提示。
7. **`KeyboardRimeBootstrap` 改为 `Sendable`**：后台 bootstrap 闭包捕获不再触发 Swift 6 警告，体现“`setup` 进程级只执行一次、扩展不做 deploy/maintenance”的约定。

**主模型 V2 修正：**
- 组字中插入符号/剪贴板文本时，循环选首选直到组字结束（上限 32 次）：长句分段确认时，只选一次会让符号落在未上屏文字之前。
- 剪贴板历史跳过带 `org.nspasteboard.ConcealedType` / `TransientType` 标记的内容（密码管理器复制的密码），避免密码持久化进 App Group；历史文件为 App Group 根目录 `clipboard.json`。
- 符号拆分遵循 Unicode UAX#29：源数据中“👣 + 5 个独立肤色修饰符”按标准归为一个字素簇（与 Android `BreakIterator` 一致），不做特殊处理。

### P5 实现备注（侧载 App Group / 未签名 IPA / 发布 / 图标 / 界面打磨）

1. **App Group 候选解析**：`MyTrimeCore/Shared/AppGroup.swift` 的 `AppGroup.resolveIdentifier(infoDictionary:defaultIdentifier:)` 是纯函数，按序返回 `ALTAppGroups` 中匹配 `com.my15sir.mytrime` 的项 → `ALTAppGroups` 其余项 → Info.plist `MyTrimeAppGroupIdentifier`（由 `Base.xcconfig` 的 `MYTRIME_APP_GROUP_ID` 经 `project.yml` 注入）→ 默认常量，去重保序。`AppGroupContainerResolver.resolve()` 依次尝试 `FileManager.containerURL(forSecurityApplicationGroupIdentifier:)`，把首个非 nil 容器及其封装好的 `UserDefaults(suiteName:)` 交给宿主使用；主 App 的“关于”区显示实际解析出的分组。全仓库不再直接用 `AppGroup.appGroupIdentifier` 访问容器或 `UserDefaults`（默认常量只作为解析器兜底参数）。
2. **未签名 IPA 打包与读回**：`ios/Scripts/package-ipa.sh` 先 `xcodegen generate`，再以 `CODE_SIGNING_ALLOWED=NO` 等设置 Build Release `iphoneos`，先用 ad-hoc 签名（`codesign --force --sign - --entitlements`，先扩展后主程序）把各自 entitlements（含 App Group）嵌入二进制——AltStore/SideStore/TrollStore 均从二进制读取 entitlements 改写 App Group，缺失则扩展无法共享容器——并以 `codesign -d --entitlements` 与 `codesign --verify --deep --strict` 读回；再组装 `Payload/MyTrime.app` 后 `zip -qry` 生成 `MyTrime-<MARKETING_VERSION>-unsigned.ipa` 与 `.sha256`。脚本解压回读校验主程序/扩展二进制、`RimeShared/default.yaml`、`PY_c.dict.yaml`、两个 JSON 资源、`lipo -archs` 必须为 `arm64`、`otool -l` 的 `LC_BUILD_VERSION` 为 `platform 2` / `minos 16.0`、扩展 `NSExtensionPrincipalClass` 与 `RequestsOpenAccess=true`，并打印各层体积。版本号单点来自 `Base.xcconfig`（`MARKETING_VERSION = 0.1.0`、`CURRENT_PROJECT_VERSION = 1`）。
3. **发布流水线**：`.github/workflows/ios-release.yml` 支持 `push.tags: ['ios-v*']` 与 `workflow_dispatch`；librime 缓存 key 与 `ios-ci.yml` 相同，未命中才调用 `build-librime.sh`。手动触发只上传 `MyTrime-unsigned-ipa` artifact（IPA + `.sha256`），不创建 Release；tag 触发用 `gh release create --prerelease` 创建 Release 并附两个文件，正文含安装摘要与 SHA-256。`ios-ci.yml` 只增加 AppIcon 生成一致性检查，不构建 IPA。
4. **应用图标**：`ios/Scripts/gen-app-icon.py` 用 Pillow 从 `app/src/main/ic_app_icon-playstore.png` 生成 iOS 14+ 单尺寸 1024×1024 `AppIcon`。原图带 alpha，直接提交会在 App Store/系统渲染时出现黑底或透明异常；脚本将透明区域铺白（选择白色而非取边缘色：图标主体为彩色图形、白底最接近 Android 启动器默认浅色底且对所有系统外观稳定），转 RGB 后 Lanczos 缩放到 1024，输出无时间戳的确定性 PNG 与 `Contents.json`。生成物提交；CI 的 `core-tests` 安装 Pillow 后重跑脚本并 `git diff --exit-code`。
5. **界面打磨**：符号/剪贴板/选项/计算器面板的顶栏/底栏按钮统一改用功能键配色 `offKeyBackground` / `offKeyText`（浅色下不再白底白字，和主键盘功能键一致）。选项面板开关显示名通过 `OptionSwitchName.displayName(for:)` 映射（`ascii_mode→中/英`、`emoji→Emoji`、`full_shape→全/半角`、`ascii_punct→中/英标点`、`simplification→简/繁`、`traditionalization→繁/简`，未知原样返回），`accessibilityIdentifier` 仍保留内部名。新增 UI 用例 `testLightModePanelButtonsHaveContrast` 以 `symbols.back` 中心与其下方底栏背景像素亮度差 > 0.05 做断言并附截图。
6. **文档与许可**：`ios/README.md` 覆盖与 Android 版的关系、功能、系统要求、侧载安装/7 天重签、首次使用与完全访问影响、方案/选项、剪贴板隐私、已知限制、源码构建、目录结构与 V1–V4 验证。`ios/THIRD_PARTY_NOTICES.md` 逐项记录链接进 `CRime.xcframework` 的组件（含实际编译的 darts-clone）与共享数据的许可证/版权/来源文件；无版权头的数据文件明确标注“待确认”，未臆造。

### P6 实现备注（个人自用精简 + 扩展注册诊断）

背景：真机（iOS 18+，Sideloadly 侧载）反馈“App 能装，但设置 › MyTrime 里没有键盘项、键盘列表找不到 MyTrime”。用户只用小鹤双拼、英文与虎码，因此本轮同时做“精简”和“诊断”。

1. **iOS 专用精简数据集**：新增 `ios/RimeData/`（`default.yaml`、`tigress.schema.yaml` 两份覆盖文件）与 `ios/Scripts/assemble-rime-data.sh <dst>`：按白名单从 `app/src/main/assets/shared/` 复制 `double_pinyin_flypy.schema.yaml`、`pinyin_simp.dict.yaml`、`tigress.schema.yaml`、`tigress.dict.yaml`、`tigress_ci.dict.yaml`、`tigress_simp_ci.dict.yaml`、`tigress.extended.dict.yaml`、`symbols.yaml`、`rime.lua`、`opencc/`，再用 `ios/RimeData/` 同名文件覆盖；脚本末尾打印清单并在出现 `PY_c` 时失败。`project.yml` 的“复制 Rime 共享数据”构建脚本与 CI 的 RimeBridge 集成测试都调用该脚本（单一白名单来源）。不再打包 `PY_c.*` 与 `mytrime.trime.yaml`（配色 JSON 仍在构建期由共享文件生成，但运行期不再需要它）。数据源仍在 `app/src/main/assets/shared/`，不改 Android 侧文件。
   - `RimeData/default.yaml`：以 shared 版为基础，`schema_list` 只保留 `double_pinyin_flypy`、`tigress`（顺序即此）。
   - `RimeData/tigress.schema.yaml`：只改反查 —— `dependencies: [double_pinyin_flypy]`、`reverse_lookup.dictionary: pinyin_simp`、`reverse_lookup.prism: double_pinyin_flypy`、`tips: "〔双拼〕"`，删除 `preedit_format`；`` ` `` 前缀、recognizer pattern 等不变。文件头注释写明与 Android 版的差异及原因。
   - `AppGroup.defaultSchemaId` 改为 `double_pinyin_flypy`；`DeploymentStamp` 指纹本来就按 RimeShared 实际文件计算，新数据集下首次部署/重部署判定不变（RimeDeployerTests 已改为断言两份方案的编译产物与 `schema_list` 顺序）。
   - `package-ipa.sh` 读回改为要求 `RimeShared/double_pinyin_flypy.schema.yaml`、`pinyin_simp.dict.yaml`、`tigress.schema.yaml`，并断言 IPA 内文件清单不含 `PY_c`。
2. **键盘精简**：`ToolbarAction` 去掉 `calculator`/`clipboard`/`settings`，新增 `switchSchema`；工具栏顺序为 `中/En`、方案键（短名：小鹤双拼→“鹤”、虎码→“虎”）、`符`、`收起`。方案循环逻辑是 `MyTrimeCore/Schema/SchemaCycle.swift` 的纯函数 `next(after:in:)` 与 `shortName(for:displayName:)`（Linux 单测覆盖），键盘面板把选择结果经 `InputController.selectSchema` 应用并写回 App Group `selectedSchemaId`。**删除**：`CalculatorView` / `ExpressionEvaluator` / `CalculatorState`、`ClipboardView` / `ClipboardHistory`、`OptionsPanelView` / `OptionSwitchName` / `HostAppLauncher` 及对应单测、UI 用例和 `-MyTrimeUITestClipboardSeed` 注入；`InputController` 的剪贴板插入逻辑一并移除（符号/字面插入保留）。`KeyboardUI` 包内删除相应源文件，`project.yml` 与 `Package.swift` 无需额外改动（按目录自动收录）。
3. **主 App 精简 + 诊断**：主页保留部署状态（含重新部署）、启用步骤（明确写“设置 › 通用 › 键盘 › 键盘 › 添加新键盘 › MyTrime”并**必须打开“允许完全访问”，否则键盘读不到词库**）、方案选择（两项）、键盘预览、关于，并删除对已移除功能的说明。新增“诊断”区（`diagnostics.*` 标识符）：`DiagnosticsCollector`（主 App 侧）枚举 `Bundle.main.builtInPlugInsURL` 下的 `.appex` 读出 `CFBundleIdentifier` / `NSExtensionPointIdentifier`，探测 App Group 容器可写性（写入并删除临时文件），读 Info.plist 的 `ALTAppGroups`；`DiagnosticsReport`（`MyTrimeCore/Diagnostics`，Linux 可测）负责前缀判断（`<app>.` 前缀）、缺失/不匹配文案与文本格式化；“复制诊断信息”按钮用 `UIPasteboard.general` 写入。UI 测试新增 `testDiagnosticsShowsKeyboardExtension` 断言诊断区出现 `com.my15sir.mytrime.keyboard`。
4. **测试与文档**：UI 测试 `testTypeNihcProducesNihao`（默认小鹤双拼 `nihc`→“你好”）、新增 `testSchemaKeyCyclesToTigress`（点方案键显示“虎”，输入虎码一码字 `u` 出“的”，再点循环回“鹤”），删除计算器/剪贴板/选项面板用例；RimeBridge 测试把 `PY_c` 用例改为 `double_pinyin_flypy`（`nihc`→你好、`riqi`/`uijm` 走 lua 过滤器、`ni` 候选上限），新增虎码反查用例 `` `nihc `` 断言有候选且 preedit 含“〔双拼〕”，`testTigress` 保留；`testDefaultSchemaIsDoublePinyinFlypy` 断言 `schema_list` 顺序且不含 `PY_c`。README 增加“找不到键盘”排查（诊断区、Sideloadly 不要勾选移除扩展类选项、重新签名）并强调“允许完全访问”。
5. **未能本地验证**：Linux 无法跑 librime 集成测试与 iOS UI 测试，`testTigressReverseLookupWithDoublePinyin` 对 preedit tips 的断言、`testSchemaSwitchesExposeAsciiAndFullShape` 与 `testCandidateCap` 在新数据集下的具体候选数需 CI 复核；真机侧载诊断区行为需用户读回。

### P7 实现备注（从签名读取真实 App Group）

背景：用户用 Sideloadly 免费账号侧载 ios-v0.1.1 后，真机诊断显示主 App Bundle ID 被改成 `com.my15sir.mytrime.BXXASHN5CG`、扩展 ID 前缀校验通过，但 `App Group：未解析到可用容器`、`ALTAppGroups：无`。原因是 Sideloadly 改写 Bundle ID 与 App Group 时不写 `ALTAppGroups`，旧的候选（`ALTAppGroups` → Info.plist 自定义键 → 默认常量）全部拿不到容器；真实分组只在进程自身的签名里。

1. **纯函数解析（`MyTrimeCore/Shared/AppGroupEntitlements.swift`，Linux 单测）**：`applicationGroups(fromSignedData:)` 在任意字节数据中查找所有 `<?xml … </plist>`（也兼容省略 XML 声明、以 `<plist` 开头的片段），逐个用 `PropertyListSerialization.propertyList(from:options:format:)` 解析；根字典直接含 `com.apple.security.application-groups`（codesign / ad-hoc entitlements）或含 `Entitlements` 子字典（`embedded.mobileprovision`）时收集其字符串数组，去重保序；解析失败的片段（包括二进制垃圾里孤立的 `<?xml`、截断的 plist）被跳过，不崩溃、不抛错；支持非零 `startIndex` 的 Data 切片。`derivedGroupCandidates(appBundleIdentifier:)` 返回 `group.<bundleId>`，扩展 ID 以 `.keyboard` 结尾时先去掉该后缀，保证 App 与扩展推导出同一个主 App 分组。
2. **候选顺序扩展（`AppGroup.resolveIdentifier`）**：签名新增默认参数 `entitlementGroups: [String] = []` 与 `appBundleIdentifier: String? = nil`（旧调用无需修改）。候选顺序：`entitlementGroups` 中含 `com.my15sir.mytrime` 的项 → 其余 `entitlementGroups` → `ALTAppGroups`（匹配项优先，原规则）→ `derivedGroupCandidates` → Info.plist 的 `MyTrimeAppGroupIdentifier` → `defaultIdentifier`，去重保序。
3. **运行时读取（`RimeBridge/AppGroupContainerResolver.swift`）**：`resolve` 新增默认参数 `bundle: Bundle = .main`（`infoDictionary` 默认改为 `nil`，表示读 `bundle.infoDictionary`），Swift 5 模式下默认参数不引用 `@MainActor` 成员。`entitlementGroups(bundle:)` 先读 `embedded.mobileprovision`（自身 bundle 的 `bundle.url(forResource:withExtension:)`；若自身是 `.appex` 且读不到，再试主 App 的，即 `bundleURL` 上两级），再读自身可执行文件 `bundle.executableURL`：`Data(contentsOf:options: .alwaysMapped)` 映射后只截取**末尾 1MB** 扫描（codesign 签名在文件尾部，避免扩展内存峰值）；`appBundleIdentifier` 传 `bundle.bundleIdentifier`。`ResolvedAppGroup` 新增 `triedCandidates`（按序探测过的全部候选）与 `entitlementGroups`（签名中读到的分组）供诊断使用；主 App、扩展、`KeyboardRimeBootstrap`、`KeyboardPreviewView` 仍全部走这一个 resolver。
4. **诊断区**：`DiagnosticsReport` 新增 `entitlementGroups` / `triedCandidates`，`formattedText()` 追加 `签名中的 App Group：…/无` 与 `尝试过的候选：…` 两行；主 App 诊断区新增 `diagnostics.entitlementGroups`、`diagnostics.candidates` 两行；`DeploymentEnvironment` 透传 resolver 的两个字段。单测新增 `AppGroupEntitlementsTests`（真实格式样本：二进制中夹 codesign entitlements XML、CMS 二进制中夹 mobileprovision plist 且 `application-groups` 为 `["group.com.my15sir.mytrime.BXXASHN5CG"]`、随机字节返回空、多片段去重保序、Data 切片、`.keyboard` 后缀去除）与 `AppGroupTests` 的候选顺序/去重用例、`DiagnosticsReportTests` 的新两行格式化用例。
5. **文档与本地验证**：`ios/README.md` 侧载说明与“找不到键盘”排查补充 Sideloadly 不写 `ALTAppGroups` 的事实与签名读取机制。本地验证：`MyTrimeCore` `swift test` 全过；改动 Swift 文件 `swiftc -parse` 通过；grep 确认主 App / 扩展 / `KeyboardRimeBootstrap` / `KeyboardPreviewView` 均调用 `AppGroupContainerResolver.resolve`。真机（Sideloadly 侧载）诊断区能否读出 `group.com.my15sir.mytrime.BXXASHN5CG` 并拿到可写容器需用户读回；Linux 上无法运行 RimeBridge 测试（依赖 `CRime.xcframework`），签名读取路径只做了 `-parse` 与纯函数单测。


### P8 实现备注（构建期预编译词库，不再依赖 App Group 部署）

**根因（真机诊断）**：用户用 Sideloadly 免费账号侧载 ios-v0.1.2，主 App Bundle ID 被改为 `com.my15sir.mytrime.BXXASHN5CG`、扩展为 `com.my15sir.mytrime.BXXASHN5CG.keyboard`；诊断显示 `App Group：未解析到可用容器`、`签名中的 App Group：无`。免费账号签名根本没有 App Group，主 App 部署到 App Group 的词库键盘永远读不到；另外主 App 部署报“部署产物缺失：double_pinyin_flypy.schema.yaml, tigress.schema.yaml”。结论：改为**构建期预编译**，CI 用 librime 编译好 `build/` 随 IPA 放进 `RimeShared/build/`，主 App 与键盘都不再部署，直接加载预编译产物。

**librime 依据（已核实）**：
- `ios/third_party/librime/src/rime/setup.cc:73-80`：`prebuilt_data_dir` 默认 `shared_data_dir/build`，`staging_dir` 默认 `user_data_dir/build`。
- `ios/third_party/librime/src/rime/service.cc:181-187`：`CreateDeployedResourceResolver` 先查 `staging_dir`，不存在再回退 `prebuilt_data_dir`；schema 配置（`config_component.cc:162`）、词典/棱镜（`dictionary.cc:495`）、反查（`reverse_lookup_dictionary.cc:322`）都走它。
- 运行时加载不检查源文件时间戳（`ConfigNeedsUpdate` 只在部署任务里用）。

**实现**：
1. **CI 预编译**：`RimeBridgeTests/PrebuildTests.swift` 新增 `testExportPrebuiltData`（`TEST_RUNNER_RIME_SHARED_DIR` 为 shared、临时目录为 user，`RimeEngine.setup` + `deploy(fullCheck: true)`，把 `<user>/build/` 除 `user.yaml` 外全部复制到 `TEST_RUNNER_MYTRIME_PREBUILT_OUT`，断言存在 `default.yaml`、两套 `.schema.yaml` 与至少一个 `.prism.bin`/`.table.bin`）与 `testPrebuiltRuntime`（全新进程以含 `build/` 的目录为 shared、新的临时空目录为 user，`setup` 时 `stagingDir`/`prebuiltDataDir` 都指向 `<shared>/build`，**不调用 deploy**，断言 `schemaList` 为 `[double_pinyin_flypy, tigress]`、flypy `nihc` 首选“你好”、tigress `u` 含“的”、`` `nihc `` 有候选）。两个用例必须用 `-only-testing` 各自单独起进程（librime `setup` 进程内只生效一次）；默认运行靠 skip 不干扰现有测试。新增 `ios/Scripts/prebuild-rime-data.sh <simulator-udid>`：组装 `ios/build/rime-shared-src`（不含 `build/`）→ 跑 `testExportPrebuiltData` 导出 `ios/build/rime-prebuilt` → 组装 `ios/build/rime-verify`（源 + `build/`）→ 跑 `testPrebuiltRuntime`；任一步失败退出非零，变量统一 `${VAR}` 写法（兼容 macOS bash 3.2 紧跟全角字符的解析问题）。`assemble-rime-data.sh` 增加：`ios/build/rime-prebuilt/` 存在则复制为 `<DST>/build/`，`MYTRIME_REQUIRE_PREBUILT=1` 时缺失即失败；`project.yml` 构建脚本在 `CONFIGURATION=Release` 时导出该变量。`ios-ci.yml` 新增 job `rime-prebuilt`（needs `librime`）上传 artifact `rime-prebuilt`，`ui-tests` 与 `build-ios` 增加 needs 并下载到 `ios/build/rime-prebuilt`，`build-ios` 读回新增 `RimeShared/build/{default.yaml,double_pinyin_flypy.schema.yaml,tigress.schema.yaml}` 与 `*.prism.bin` 检查；`ios-release.yml` 在 `package-ipa.sh` 前选模拟器并运行 `prebuild-rime-data.sh`，`package-ipa.sh` 读回新增 `RimeShared/build/*.schema.yaml` 与 `.prism.bin` 存在性检查。**不改** `build-librime.sh`（避免缓存失效）。
2. **RimeEngine / 键盘**：`RimeEngine.setup` 新增可选参数 `prebuiltDataDir: String? = nil, stagingDir: String? = nil`，非 nil 时写入 `RimeTraits` 已有字段。`KeyboardRimeBootstrap` 重写为预编译模式：shared = 主 App 的 `RimeShared`（扩展 bundle 上两级），`prebuiltDataDir` 与 `stagingDir` 都 = `RimeShared/build`；`user_data_dir` = App Group 容器 `Rime/`（可用时）否则扩展自己的 `Application Support/Rime`（确保创建）。不再读版本戳、不再要求 App Group；`RimeShared/build/default.yaml` 不存在返回 `.missingPrebuiltData`，提示“键盘词库缺失，请重新安装 MyTrime”。方案选择持久化在 App Group 不可用时回退扩展 `UserDefaults.standard`。`KeyboardViewController` 删除“App Group 不可用就报错返回”分支。
3. **主 App 精简**：删除部署流程与 UI（部署状态、重新部署、取消、熄屏抑制、“首次部署约 1 分钟”文案）和“输入方案”选择区。新增“词库”区：显示“内置预编译词库”及 `RimeShared/build` 文件数与总大小、librime 版本、引擎是否就绪（`engine.status` 标识，就绪时 label 含“已就绪”，否则显示失败原因）。主 App 引擎同样用预编译模式（`user_data_dir` = 主 App `Application Support/Rime`），供键盘预览使用。保留：启用键盘步骤（文案改为开启“允许完全访问”可让将来的用户词库在 App 与键盘间共享；当前不开也能用中文）、键盘预览、诊断区（新增 `diagnostics.prebuilt`：预编译词库文件数/是否存在）、关于。删除不再使用的部署代码：`RimeDeployer`、`StagingSynchronizer`、`DeploymentStamp`、`SHA256` 及其测试、`RimePaths` 中只为部署服务的成员；`AppGroupContainerResolver` 与诊断保留。
4. **测试与文档**：UI 测试 `waitForDeployment` 改为等待 `engine.status` 含“已就绪”（改名 `waitForEngineReady`），`testDiagnosticsShowsKeyboardExtension` 增加 `diagnostics.prebuilt` 断言，其余用例保持；RimeBridge 删除部署相关用例，`TestEnvironment` 改为一次 deploy 到临时目录后供 `RimeEngineTests`/`RimeInputEngineTests` 使用，`KeyboardRimeBootstrap` 用例改为新语义（缺 `build/default.yaml` 报 `.missingPrebuiltData`、路径推导）；MyTrimeCore Linux 测试全部通过。`ios/Config/Base.xcconfig`：`MARKETING_VERSION = 0.2.0`、`CURRENT_PROJECT_VERSION = 4`。README 更新为安装后无需等待部署、“允许完全访问”不再是必需、排查说明；本备注记录根因与 librime 依据。

### P9 实现备注（去粗糙化 + 剪贴板/常用语，0.3.0）

1. **P9a 打字手感与视觉**：中文 26 键改为三行等宽错行布局并去掉底部「英」键（En 统一走工具栏 `中/En` 切换 `ascii_mode`，En 下呈现 Shift 键）；新增 `q…p` 上滑 `1…0`、`z` 上滑 `` ` ``（虎码反查）、`b` 上滑 `/`；数字页扩充为 4 行并新增 `#+=` 符号页；`KeyboardView` 去掉 `isExclusiveTouch`、支持多点触控与行内最近热区、气泡上移至 `KeyboardPanel` 覆盖层避免压手指、功能键改用 SF Symbols 与立体阴影；新增 `ThemeDerivation` 固定深色高对比色板与注解对比度校正；候选栏按 14pt 预编辑 + 28pt 候选分配不裁切；工具栏改为 5 键紧凑排布；新增 `KeyboardSizing` 适配 iPhone 横屏（200pt）与 iPad（竖屏 320pt / 横屏 360pt）。
2. **P9b 剪贴板与常用语（无 App Group，本进程沙盒闭环）**：
   - `MyTrimeCore/Clipboard/`：`ClipboardHistory`（恢复 P4 并加固：单条 5000 字符截断、普通条目上限 50、置顶不淘汰、`shouldRecord(types:)` 过滤 `ConcealedType` / `TransientType` / `AutoGeneratedType`）、`PhraseStore`（增删改、置顶不变量、区内排序、多行导入、上限 500、损坏文件恢复为空）、`ClipboardStorage`（`Application Support/MyTrime/{clipboard,phrases}.json`）、`ClipboardMonitor`（依赖注入 `PasteboardReading`；`hasFullAccess == false` 绝不访问剪贴板；先查 `hasStrings`/`types` 再读 `string` 避免无谓粘贴提示；首次 poll 不设 `freshEntry`，后续变化设 20 秒有效的快捷条建议）。
   - `KeyboardUI/`：`SystemPasteboard` 包装 `UIPasteboard.general`；`ClipboardPanelView` 双标签面板（`clip.back`、`clip.tab.clipboard` / `clip.tab.phrases`、`clip.clear` → 3 秒复原 `clip.confirmClear`、`phrase.reorder`、`phrase.add`、`clip.list` / `clip.item.<idx>`、`clip.noAccess`、`clip.empty` / `phrase.empty`、`clip.toast`；左滑 `performsFirstActionWithFullSwipe = false` 避免误删）；`ToolbarView` 中间空位接入 `toolbar.clipSuggestion` 与 `toolbar.clipSuggestion.close`；点击剪贴板/常用语条目复用 `InputController.insertLiteral`，组字中先上屏首选再插入。
   - 宿主与收尾：`KeyboardViewController` 在 `viewWillAppear` / `textDidChange` 轮询剪贴板并刷新快捷条；`KeyboardPreviewController` 在 `-MyTrimeUITestResetState` 下不轮询系统剪贴板并支持 `-MyTrimeUITestClipboardSeed <文本>` 注入；`AppViewModel` 重置参数同步清理两个 JSON；删除死代码 `KeyboardRimeBootstrap.forPaths`；版本升级至 `0.3.0 (5)` 并更新 README。

### P9c 实现备注（候选去表情 + 符号与表情分离，0.3.1）

1. **候选默认不含表情**：新增 `ios/RimeData/double_pinyin_flypy.schema.yaml`（基于共享版，唯一功能差异为 `switches` 中 `emoji` `reset: 0`），`ios/RimeData/tigress.schema.yaml` 同步将 `emoji` 改为 `reset: 0`，均保留开关与 `simplifier@emoji` 滤镜供后续设置项按需开启；新增 Python 单测 `ios/Scripts/tests/test_rime_overrides.py`（并接入 `ios-ci.yml` 的 `core-tests`）与 `RimeEngineTests.testEmojiCandidatesOffByDefault`。
2. **符号/表情分离与工具栏 6 键**：
   - `MyTrimeCore`：新增 `SymbolPanelCategory`（`.symbols` / `.emoji`）与 `SymbolPanelStore.panels(in:)`，JSON 内 21 个面板互不重叠地分属两类（符号顺序 `history, cn, ascii, math, symbol, list, unit, symbollist` + 其余非表情；表情顺序 `emoji`「表情」、`emoji_full`「全部」、`yanwenzi`「颜文字」+ 运行时 `emoji_history`「最近」）；`SymbolHistory` 新增 `emojiDefaultsKey = "emojiHistory"`、纯函数迁移 `migrate(symbols:emoji:emojiTexts:)` 与符号专用 `displayItems`（历史在前，补齐 30 个默认常用符号）；`ToolbarModel` 改为 6 键（`中/En`、`鹤/虎`、剪贴板、`符`、`表情`、`收起`），`toolbar.symbols` 直接显示文字「符」，新增 `ToolbarAction.emoji` / `toolbar.emoji`（`face.smiling`）。
   - `KeyboardUI` / 宿主：`SymbolPanelView` 接收 `category`，隔离 Tab、无障碍前缀（`symbols.*` / `emoji.*`）与各自历史写入；`ToolbarView.buttonWidth` 44→40 保证 375pt 宽时 6 键加剪贴板快捷条槽位 ≥ 48pt；`KeyboardPanel` 接入 `.emoji` 并在加载时幂等迁移旧混合历史；`AppViewModel` 的 UI 测试重置同步清除 `emojiHistory`。
   - 测试与版本：改写 `testSymbolPanelInsertsSymbol`（默认常用第 0 项为「，」、切中文截图 11、断言无「表情」Tab、保留深色截图 13），新增 `testEmojiPanelIsSeparate`（截图 12）与 `testCandidatesHaveNoEmoji`（截图 29）；版本升级至 `0.3.1 (6)` 并更新 `ios/README.md`。

### P10 实现备注（安卓主题驱动键盘，0.4.0）

以 `app/src/main/assets/shared/mytrime.trime.yaml` 的 `preset_keyboards` + `preset_keys` 驱动 iOS 主键盘与 4×6 数字键盘（保留 0.3.1 候选默认无表情、符号/表情两面板分离、工具栏 6 键与 260pt 竖屏高度），分 P10a（数据与逻辑）与 P10b（界面与发布）两阶段交付：

1. **构建期布局生成与模型**（Task 1–2）：新增 `ios/Scripts/gen-keyboard-layouts.py` 与 `test_gen_keyboard_layouts.py`，生成确定性的 `ios/MyTrimeKeyboard/Resources/keyboard_layouts.json`（含 `default` / `number`）；`MyTrimeCore` 拆出 `KeyAction.swift`、`KeyboardLayoutStore.swift`，删除旧 `.english` / `.symbols` 布局，解析失败回退 `builtin`。
2. **控制器动作与编辑指令**（Task 3–4）：`TextOutput` / `TextOutputBuffer` 新增保序 `.moveCursor(Int)`；`InputController` 实现 `.pair`、`.text`、`.escape`、`.clear`、`.moveCursor`、`.insertDate`、`.toggleAscii`、`.switchToEnglish` 与中文模式 Shift 大写键码；新增 `EditHost` 与 `EditCommandExecutor`（无完全访问权限绝不触碰剪贴板/文本并返回提示）；`RimeInputEngineTests` 新增 `testAndroidPairsWithRealEngine`。
3. **手势状态机与按键配色**（Task 5–6）：新增 `KeyGestureModel`（纯逻辑、Linux 全覆盖：20pt 滑动阈值、8pt 空格光标步长、0.3s 长按/连发延迟、0.03s 连发间隔）；`gen-color-schemes.py` 导出布局引用的 `custom_colors`，`ThemeDerivation.keyColor` 按「本方案自定义 → 强调色回退 `default` → `standard`（派生深色取 P9 深色色板）」解析，实现红色退格与蓝色回车且深色普通键不泛白。
4. **绘制、宿主装配、CI 与测试**（Task 7–8）：拆出 `KeyView.swift`（无阴影、圆角 12、横隙 4 / 纵隙 6、竖屏 54pt 行高与 48pt 可见键高、居中主标签与贴顶居中副标签、视图移除/取消/重建时停定时器），`KeyboardView` 改用 `update(layout:shiftState:isAsciiMode:isComposing:)` 并在末键距右边 < 1% 时补齐边缘；`KeyboardPanel` 接入 `onEditCommand` 与候选栏 2 秒临时提示；扩展与预览页接入 `KeyboardLayoutStore.load(bundle: .main)`、`adjustTextPosition(byCharacterOffset:)` / `selectedTextRange`、`EditHost` 与 `InputFieldMode`；`project.yml` / `ios-ci.yml` / `package-ipa.sh` 纳入 `keyboard_layouts.json`；改写并新增 UI 测试与截图 25–28；版本升级至 `0.4.0 (7)`。

**与安卓的有意差异**：

| 安卓 | iOS P10 | 原因 |
|---|---|---|
| 键盘高 262、纵向间隙 10 | 键盘高 216、纵向间隙 6 | 用户要求：小屏不加高，按键放大（竖屏每行 54pt、按键可见高 48pt） |
| 无地球键 | 系统要求时在主键盘空格左侧插入，宽 10，空格 38 → 28 | iOS 要求可切换键盘；数字页不放，点「返回」即可 |
| `a` 上滑全选、`7` 长按全选 | `a` 上滑改为 `=`（同长按）；`7` 去掉长按 | iOS 无全选接口 |
| `letter` 键盘 | 不单独生成；`EN` 键 = 回主键盘并打开 `ascii_mode` | 与 `default` 只差逗号长按 |
| `.` 长按进入 `bqfh1` 子键盘 | 打开现有符号面板 | 表情子键盘与符号面板内容重复 |
| 数字页 4×6 | 4×7，左侧加 `，。？！：、`，原 `{}` `_` `【】` `[]` 改为长按 | 用户要求：数字页要有日常标点 |
| `Menu` 弹出方案选择 | 循环切换小鹤 / 虎码 | 只有两个方案；选择面板归 P11 |
| `Clear`（退格左滑） | 组字中清空编码；空闲时等同一次退格 | 避免误滑清掉整段文字 |
| 按键气泡、震动默认关 | 保持现有开启 | P11 提供开关 |
| 工具栏为设置/收起/计算/符号/剪贴板 | 保持 0.3.1 的 6 键（符号与表情分开） | 计算器与设置面板归 P11 |

### P11 实现备注（键盘内设置，0.5.0）

计划：`ios/docs/plans/2027-01-01-in-keyboard-settings.md`。

1. **存储**：`KeyboardSettings` 只编码与默认值的差异，写入 `Application Support/MyTrime/settings.json`（原子写）；解码逐项容错，升级后新增的工具栏按钮自动补在末尾。修改前先重读文件，避免多个键盘实例互相覆盖。
2. **布局叠加**：`KeyboardLayoutStore.applying(_:)` 每次从随包布局重新叠加，不改 `keyboard_layouts.json`。字母键上滑原本与长按相同时随长按一起改，另有用途的（如 `x` `c` `v` 的剪切、复制、粘贴）不动。
3. **字母键长按的自定义内容原样上屏**：默认的长按符号经 rime 按中英文转全半角；用户自选的内容不转换，选 `?` 就出 `?`。
4. **入口**：长按 `中/En`，因此该按钮不可隐藏。面板视图为 `SettingsPanelView`，扩展与预览页共用。
5. **剪贴板只留工具栏入口**（0.5.1）：安卓主题里 `v` 与 `。` 长按都打开剪贴板，生成脚本用 `IOS_DEFAULT_LONG_CLICK` 改为 `v` 无长按、`。` 出 `?`；`，` `。` 同时加入长按设置。

## 6. 风险
1. **librime iOS 交叉编译**（最高风险）：具体风险点见 3.2 的 iOS 专项选项；备选为 `ghostflyby/librime-xcframework`。插件 commit 与 librime 1.18.0 的兼容性需在 P1 CI 中验证。
2. **扩展内存**：PY_c 词库最大，需在真机测量；超限时 PY_c 改为可选下载方案。
3. **macOS CI 额度**：严格路径过滤 + 缓存；必要时改为手动触发。
4. **真机验证**：模拟器无法覆盖内存上限与完全访问行为，P5 需用户真机侧载验证（记录 jetsam 峰值、完全访问开关前后的降级行为）。
5. **部署中断不可恢复**（Hamster #411/#653）：两步部署 + 熄屏抑制 + 超时重试。
6. **librime 版本回归**（Hamster #589）：锁定 1.18.0，CI 对 lua 过滤器与常用开关做冒烟测试【R#19】。
7. **iOS 与 Android 的 librime 版本不同**（1.18.0 vs 1.17.0）：两端数据各自在设备上部署，互不影响；建议后续 Android 也升级到 1.18.0（需另行确认）。
