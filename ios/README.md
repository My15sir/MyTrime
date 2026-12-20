<!--
SPDX-FileCopyrightText: 2026 MyTrime contributors

SPDX-License-Identifier: GPL-3.0-or-later
-->

# MyTrime iOS

> **与 Android 版的关系**：这是同文输入法（Trime）Android 分支 MyTrime 的 iOS 移植版。iOS 版不是把 Android 工程搬进 Xcode，而是在 `ios/` 下独立实现一套原生的 Swift/SwiftUI/UIKit 主 App 与键盘扩展，共用同一套 Rime 引擎（librime 1.18.0）、同一份 `app/src/main/assets/shared/` 共享数据与相同的交互约定。Android 代码与子模块仍保留在仓库根目录，供共享数据与源码构建使用。

MyTrime iOS 采用 GPL-3.0-or-later 许可；第三方组件与 Rime 数据的许可见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。

## 功能概览

P0–P6 已实现并使用原生代码交付（P6 为个人自用精简 + 扩展注册诊断）：

- **键盘与输入**（P3）
  - 中文 26 键（小鹤双拼 / 虎码共用）、英文 26 键、数字布局，按当前方案自动选择。
  - 候选栏（横向候选、展开网格）、预编辑区显示、空格上屏、回车交给 Rime 的 scheme editor。
  - 候选翻页、选择、数字选词、Shift/CapsLock、长按删除、地球键、按键气泡与触感反馈。
  - 浅色 / 深色主题，配色来自共享 `mytrime.trime.yaml` 的 `preset_color_schemes`（构建期生成 JSON）。
  - 独立 `RimeBridge`（ObjC++）封装 librime C API；Lua / octagram / predict 三个插件随引擎静态链接。
  - 主 App 内提供“键盘预览”页，用同一套 `KeyboardView` / `InputController` 验证输入链路。
- **数据与部署**（P2 / P6）
  - App 首次启动自动部署：主 App 内两步部署到 App Group 的 `Rime/`，带版本戳、中断重试与超时；扩展只做轻量 `setup`，不做 `maintenance`/`deploy`。
  - iOS 专用精简数据集：构建期由 `ios/Scripts/assemble-rime-data.sh` 按**白名单**从 `app/src/main/assets/shared/` 取子集（小鹤双拼 + 虎码两套方案、`pinyin_simp.dict.yaml`、`tigress*.dict.yaml`、`symbols.yaml`、`rime.lua`、`opencc/`），再用 `ios/RimeData/` 的同名文件覆盖（`default.yaml`、`tigress.schema.yaml`），产物为 App bundle 内的只读 `RimeShared/`（约 16MB）。**不再包含** `PY_c.*` 与 `mytrime.trime.yaml`。
  - 内置方案：小鹤双拼（`double_pinyin_flypy`，默认）与虎码（`tigress`，反查走小鹤双拼，`` ` `` 前缀）；方案切换保存在 App Group。
- **工具栏与符号面板**（P4 / P6）
  - 工具栏：`中/En`（中英切换）、方案键（显示当前方案短名：小鹤双拼→“鹤”、虎码→“虎”，点击在方案间循环切换并写回 App Group）、`符`（符号/表情面板）、`收起`。
  - 符号/表情面板：多 Tab 网格、最近使用去重、点击上屏（中文组字中按约定先提交首选或先清组字）。
  - P6 已移除计算器、剪贴板历史与选项面板（个人自用精简，减少扩展内存与权限面）。
- **主 App 与诊断**（P5 / P6）
  - 主页：部署状态（含重新部署）、启用键盘步骤（含“允许完全访问”）、方案选择、键盘预览、诊断区、关于。
  - 诊断区逐行显示：键盘扩展是否随 App 打包（`.appex` 的 Bundle ID / 扩展点）、扩展 Bundle ID 与主 App 前缀校验、实际 App Group 与容器可写性、侧载工具写入的 `ALTAppGroups`、签名中的 App Group（P7，从可执行文件 entitlements / `embedded.mobileprovision` 读到的真实分组）与按序尝试过的候选，并支持一键“复制诊断信息”。

## 系统要求

- iOS / iPadOS **16.0 或更高版本**（`project.yml` deploymentTarget 16.0）。
- 主 App 与键盘扩展均为 arm64（真机）或模拟器架构；iOS 版不提供越狱插件或 Android 兼容层。
- 侧载安装需要一台可运行 AltStore / SideStore / Sideloadly 的电脑或设备；或使用 TrollStore（见下文）。
- 从源码构建需要 macOS + Xcode（含 iPhoneOS SDK）、XcodeGen、Git、CMake、Python 3 与子模块源码。

## 安装

发布页提供**未签名 IPA**（CI 从 `ios-v*` tag 构建），文件名为 `MyTrime-<版本>-unsigned.ipa`，同目录附 `.sha256` 校验文件。

1. 从 [Releases](https://github.com/My15sir/MyTrime/releases) 下载对应版本的 `.ipa` 与 `.sha256`，可选校验：
   ```sh
   shasum -a 256 MyTrime-0.1.0-unsigned.ipa
   ```
   与 `.sha256` 中的值一致后再安装。
2. **AltStore / SideStore / Sideloadly**：用你的 Apple ID 对该未签名 IPA 重签名并安装。免费开发者账号签名 **7 天过期**，到期后需在侧载工具中刷新重签（AltStore/SideStore 可自动续签；Sideloadly 需手动重装）；付费开发者账号签名有效期更长。
   - 侧载工具重签名会把 App Group 改写成带 Team ID 的标识；AltStore / SideStore 会同时把真实分组写入 Info.plist 的 `ALTAppGroups`，但 **Sideloadly 不会写 `ALTAppGroups`**，还会给主 App / 扩展的 Bundle ID 加上 Team 后缀（如 `com.my15sir.mytrime.BXXASHN5CG`）。因此 MyTrime 会直接从**进程自身的签名**读取真实 App Group：先读 `embedded.mobileprovision`（扩展 bundle 内没有时回退到主 App 的）里的 `Entitlements`，再扫自身可执行文件末尾 1MB 的 codesign entitlements（ad-hoc 签名即嵌在尾部），主 App 与键盘扩展走同一套解析。候选顺序为：签名中匹配 `com.my15sir.mytrime` 的分组 → 签名中的其余分组 → `ALTAppGroups`（匹配项优先）→ 由 Bundle ID 推导的 `group.<Bundle ID>`（扩展 ID 先去掉 `.keyboard` 后缀）→ `MyTrimeAppGroupIdentifier`（构建期来自 xcconfig）→ 默认常量，去重保序，逐个探测可用容器；主 App 的“关于”区会显示最终使用的分组。若解析失败，键盘会提示 App Group 不可用。
3. **TrollStore**：支持 TrollStore 的设备可直接安装该未签名 IPA（TrollStore 完成永久签名，不依赖 7 天重签）。
4. 安装后如系统提示“未受信任的开发者”，请到 **设置 › 通用 › VPN 与设备管理** 中信任对应开发者证书（AltStore/SideStore 通常自动处理）。

> “未签名”指未使用 Apple 证书签名：CI 会用 ad-hoc 签名（`codesign -s -`）把 App 与键盘扩展各自的 entitlements（含 App Group）嵌入二进制，供侧载工具读取并改写；打包脚本会校验两者 entitlements 均含 `group.com.my15sir.mytrime`。
>
> 未签名 IPA 不包含任何证书或描述文件；不承诺在未侧载/未信任的普通设备上可安装。若侧载工具改写了 Bundle ID，App 与扩展需一并重签名并保持两者 entitlements 中的 App Group 一致。

### 找不到键盘（设置 › MyTrime 里没有“键盘”项）

“App 能装但系统里看不到键盘”几乎都发生在侧载环节，先在主 App 首页底部的**诊断**区对照：

1. **键盘扩展是否随 App 打包**：诊断区应显示 `com.my15sir.mytrime.keyboard（com.apple.keyboard-service）`。若显示“未找到键盘扩展（侧载工具可能移除了扩展）”，说明侧载工具重签名时把 `PlugIns/MyTrimeKeyboard.appex` 删掉了 —— **Sideloadly 等工具里不要勾选“移除扩展 / Remove app extensions / Remove PlugIns”一类选项**，重新签名并安装。
2. **扩展 ID 与主 App 是否匹配**：扩展 Bundle ID 必须等于 `<主 App Bundle ID>.keyboard`（默认 `com.my15sir.mytrime.keyboard`）。诊断区标红“扩展 ID 与主 App 不匹配，系统不会注册键盘”时，说明侧载工具改写了主 App 或扩展的 Bundle ID 使其失去前缀关系 —— 改回默认 Bundle ID 或保持两者前缀一致后**重新签名安装**。
3. **App Group 是否可写**：诊断区应显示实际解析到的分组且“容器可写”。若显示“未解析到可用容器”或“容器不可写”，先对照诊断区的 `签名中的 App Group` 与 `尝试过的候选`：前者为空说明重签名没把 App Group 写进 entitlements / 描述文件（即使装上键盘也读不到词库）；前者有值但候选全部不可用，说明签名里的分组与系统实际分配的容器不一致 —— 重新用侧载工具签名，确认未关闭 App Group 相关选项。
4. 仍看不到时：删除设备上的旧 App（含旧扩展）后重新安装；重启一次设备让系统重新扫描键盘扩展；确认“设置 › 通用 › 键盘 › 键盘 › 添加新键盘”里是否出现 MyTrime。
5. 排查时可点诊断区的**复制诊断信息**，把内容贴到 issue 里。

## 首次使用

1. 安装并打开 **MyTrime** 主 App，等待首页部署自动完成（状态显示“已就绪”）。首次部署需处理约 16MB 精简数据并生成词库（`build/*.bin`），在旧设备上可能耗时数分钟；部署期间请保持 App 在前台，不要锁屏或强行退出。若中断，重新打开 App 会重试。
2. 进入 **设置 › 通用 › 键盘 › 键盘 › 添加新键盘…**，在“第三方键盘”中选择 **MyTrime**。
3. 点开 **MyTrime** 键盘条目，**打开“允许完全访问”** —— 不打开时键盘读不到 App Group 里的词库，只能输入英文。
4. 在任意输入框切换到 MyTrime 键盘即可使用。首次切换后系统可能提示“完全访问”，按提示确认。

### 为什么要“允许完全访问”

- iOS 的键盘扩展默认运行在受限沙盒内，**不能访问 App Group 共享容器**。
- MyTrime 的方案、词库与已部署数据放在 App Group 容器中，键盘扩展必须依靠完全访问才能读取容器内已部署的 `Rime/` 配置、用户词库与构建产物，以及 App Group 中的设置。
- **不开启完全访问的影响**：扩展拿不到 App Group 容器，通常会在键盘内提示“App Group 不可用 / 请打开 MyTrime 完成部署”之类的状态而无法正常输入。主 App 的部署与预览仍可正常使用。
- 完全访问仅用于：读取 Rime 引擎所需文件与 App Group 设置、保存用户词频/方案选择。不会上传数据；没有联网上报逻辑，也不读取系统剪贴板（P6 已移除剪贴板功能）。

### 方案切换

- 工具栏的方案键显示当前方案短名：小鹤双拼→**鹤**、虎码→**虎**（`accessibilityIdentifier` 为 `toolbar.schema`）。
- 点击方案键在 `schema_list` 的方案间循环切换（小鹤双拼 ↔ 虎码），并把选择写回 App Group 的 `selectedSchemaId`，下次拉起键盘沿用。
- 主 App 首页的“输入方案”区也能切换（效果相同）。
- 虎码方案支持反查：`` ` `` 前缀 + 小鹤双拼编码（例如 `` `nihc `` 查“你好”），候选带“〔双拼〕”提示。

### 符号面板

- 工具栏的 `符` 按钮打开；底部有“返回键盘”和删除键。符号点击按 Rime 方案规则上屏，中文组字中会先提交首选或按符号类型清组字。

## 已知限制

- **键盘扩展内存上限**：iOS 对键盘扩展有严格 jetsam 内存限制（公开资料约 48–77MB，随设备/系统浮动）。因此扩展内不做 `maintenance`/`deploy`，只在主 App 完成部署；P6 精简数据集（去掉 PY_c 全拼词库）后内存压力显著下降，真机峰值仍需实测。
- **首次部署耗时**：首次启动需从约 16MB 精简数据构建 Rime 词库，旧设备可能需要数分钟，期间请保持前台；部署失败可重试，但不会在扩展内进行。
- **不支持导入外部布局 YAML**：当前只支持随仓库共享的两套方案（小鹤双拼、虎码）与配色/符号数据；不兼容 Trime/Squirrel 的自定义布局 YAML，也不支持运行时导入外部方案文件。
- **已移除的功能**：计算器、剪贴板历史、选项面板（P6 个人自用精简）。方案切换由工具栏方案键循环完成，方案开关（如全角/Emoji）不再提供界面入口。
- 符号/表情面板只处理共享数据中的预置内容。
- 未签名 IPA 需侧载重签；免费账号 7 天后需刷新，且受 Apple 对免费开发者 App 数量与设备数量的限制。

## 从源码构建

前置：macOS（Xcode 16+，含 iOS 16+ SDK）、XcodeGen、CMake、Git、Python 3、`zip`、`lipo`、`otool`。首次克隆后初始化子模块：

```sh
git submodule update --init --checkout --recursive \
  ios/third_party/librime \
  ios/third_party/librime-lua \
  ios/third_party/librime-octagram \
  ios/third_party/librime-predict \
  app/src/main/jni/librime-lua-deps \
  app/src/main/jni/snappy
```

1. **构建 CRime.xcframework**（或复用缓存产物）：
   ```sh
   bash ios/Scripts/build-librime.sh
   ```
   产物位于 `ios/Vendor/CRime.xcframework`（`iphoneos` 与 `iphonesimulator` 两套切片）。
2. **生成 Xcode 工程**（仓库不提交 `.xcodeproj`）：
   ```sh
   cd ios
   xcodegen generate
   ```
3. **打包未签名 IPA**（XcodeGen + Release 真机构建 + 读回校验 + IPA 组装，脚本会输出 `SHA-256`）：
   ```sh
   bash ios/Scripts/package-ipa.sh
   ```
   生成 `ios/build/ipa/MyTrime-<版本>-unsigned.ipa` 与 `.sha256`；版本号来自 `ios/Config/Base.xcconfig` 的 `MARKETING_VERSION`。脚本会用 `unzip`、`lipo`、`otool -l` 与 `PlistBuddy` 检查二进制、共享数据、平台/最低系统版本与扩展 `NSExtension` 字段，任一不满足即失败。
4. **Linux 本机测试核心包**（无 Xcode 时）：
   ```sh
   cd ios/Packages/MyTrimeCore
   swift test
   ```
   `MyTrimeCore` 纯 Swift、无 UIKit，Linux 可跑单测；iOS 模拟器与 UI 测试由 GitHub Actions `ios-ci.yml` 执行。

常用脚本：
- `ios/Scripts/build-librime.sh`：交叉编译 librime + 插件为 `CRime.xcframework`，带缓存可复用。
- `ios/Scripts/assemble-rime-data.sh <dst>`：按白名单从 `app/src/main/assets/shared/` 组装精简数据集，并用 `ios/RimeData/` 覆盖同名文件；`project.yml` 的构建脚本与 CI 集成测试共用它。
- `ios/Scripts/package-ipa.sh`：生成未签名 IPA 并做读回校验（含精简数据集清单与“不含 PY_c”断言）。
- `ios/Scripts/gen-color-schemes.py`、`gen-symbol-panels.py`、`gen-app-icon.py`：由共享数据/Android 图标生成提交进仓库的 JSON 与 AppIcon，CI 会重新生成并 `git diff --exit-code`。

## 目录结构

```
ios/
├── project.yml                 # XcodeGen 工程定义（不手写 xcodeproj）
├── Config/Base.xcconfig        # Bundle ID、App Group、MARKETING_VERSION/CURRENT_PROJECT_VERSION
├── MyTrime/                    # 主 App（SwiftUI）：部署、方案、诊断、关于、键盘预览
│   └── Assets.xcassets/        # AppIcon（1024x1024 单尺寸，由 Android 图标生成）
├── MyTrimeKeyboard/            # 键盘扩展（UIInputViewController）
│   └── Resources/              # color_schemes.json / symbol_panels.json（生成物）
├── Packages/
│   ├── MyTrimeCore/            # 纯 Swift 核心：布局/配色/方案循环/诊断格式化/App Group 解析
│   ├── RimeBridge/             # ObjC++ 封装 librime C API → Swift RimeEngine/RimeSession
│   └── KeyboardUI/             # UIKit 键盘视图、候选栏、面板
├── RimeData/                   # iOS 专用覆盖文件（default.yaml、tigress.schema.yaml）
├── Scripts/                    # build-librime.sh、assemble-rime-data.sh、package-ipa.sh、生成器脚本
├── rime/                       # iOS CMake 超级工程
├── third_party/                # 子模块：librime 1.18.0 与 lua/octagram/predict 插件
├── docs/                       # DEVELOPMENT_PLAN.md、RESEARCH.md
├── THIRD_PARTY_NOTICES.md      # 第三方组件与 Rime 数据许可
├── README.md                   # 本文件
└── Vendor/CRime.xcframework    # 构建产物（不可提交）
.github/workflows/
├── ios-ci.yml                  # Linux 核心测试 + iOS 模拟器/UI 测试
└── ios-release.yml             # tag 发布未签名 IPA
```

## 验证体系

项目采用四轮验证制度（详见 `ios/docs/DEVELOPMENT_PLAN.md` 第 4 节），P5 交付同样适用：

- **V1 自检**：本地 `swift build/test`（MyTrimeCore Linux）、`bash -n` 与 `shellcheck` 脚本、YAML 语法检查、生成物确定性对比，以及 `xcodegen generate` 对临时副本的检查。
- **V2 评审复跑**：主线独立阅读 diff 并在本机重跑 V1 命令；核对接口签名、许可证头与越界改动。
- **V3 CI 读回**：GitHub Actions 日志与 artifact 真实读回；本阶段新增 `ios-release.yml`（tag 触发 Release，手动触发只上传 artifact、不创建 Release）。
- **V4 业务读回**：按阶段验收做业务级确认。P5 起需用户在真机上侧载未签名 IPA 并验证：首次部署耗时、扩展内存峰值、完全访问开关前后的降级行为以及浅色/深色界面；P6 起另需读回诊断区（扩展是否打包 / Bundle ID 前缀 / App Group 可写性）与侧载后键盘是否出现在“设置 › MyTrime”。
