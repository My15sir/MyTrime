<!--
SPDX-FileCopyrightText: 2026 MyTrime contributors

SPDX-License-Identifier: GPL-3.0-or-later
-->

# MyTrime iOS

> **与 Android 版的关系**：这是同文输入法（Trime）Android 分支 MyTrime 的 iOS 移植版。iOS 版不是把 Android 工程搬进 Xcode，而是在 `ios/` 下独立实现一套原生的 Swift/SwiftUI/UIKit 主 App 与键盘扩展，共用同一套 Rime 引擎（librime 1.18.0）、同一份 `app/src/main/assets/shared/` 共享数据与相同的交互约定。Android 代码与子模块仍保留在仓库根目录，供共享数据与源码构建使用。

MyTrime iOS 采用 GPL-3.0-or-later 许可；第三方组件与 Rime 数据的许可见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。

## 功能概览

P0–P5 已实现并使用原生代码交付：

- **键盘与输入**（P3）
  - 中文 26 键（双拼 / 全拼 / 虎码共用）、英文 26 键、数字布局，按当前方案自动选择。
  - 候选栏（横向候选、展开网格）、预编辑区显示、空格上屏、回车交给 Rime 的 scheme editor。
  - 候选翻页、选择、数字选词、Shift/CapsLock、长按删除、地球键、按键气泡与触感反馈。
  - 浅色 / 深色主题，配色来自共享 `mytrime.trime.yaml` 的 `preset_color_schemes`（构建期生成 JSON）。
  - 独立 `RimeBridge`（ObjC++）封装 librime C API；Lua / octagram / predict 三个插件随引擎静态链接。
  - 主 App 内提供“键盘预览”页，用同一套 `KeyboardView` / `InputController` 验证输入链路。
- **数据与部署**（P2）
  - App 首次启动自动部署：主 App 内两步部署到 App Group 的 `Rime/`，带版本戳、中断重试与超时；扩展只做轻量 `setup`，不做 `maintenance`/`deploy`。
  - 共享数据源唯一：`app/src/main/assets/shared/`（约 38MB，含方案、词库、symbols、emoji、OpenCC 配置与 `rime.lua`），构建期复制为 App bundle 内的只读 `RimeShared/`。
  - 内置方案：小鹤双拼（`double_pinyin_flypy`）、全拼（`PY_c`）、虎码（`tigress`）；方案切换保存在 App Group。
- **工具栏与功能面板**（P4）
  - 工具栏：方案开关（选项面板）、符号/表情面板、计算器、剪贴板、设置（选项面板）；设置按钮位于末端。
  - 符号/表情面板：多 Tab 网格、最近使用去重、点击上屏（中文组字中按约定先提交首选或先清组字）。
  - 计算器：与 Android 一致的表达式求值规则、自动补乘号、上屏与“返回键盘”。
  - 剪贴板历史：最多 50 条、置顶、清空与隐私过滤（见下文）。
  - 选项面板：列出当前方案二态 switches 并显示中文化名称，支持切换方案；另有“打开 MyTrime”按钮。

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
   - 侧载工具重签名会把 App Group 改写成带 Team ID 的标识，并把真实分组写入 Info.plist 的 `ALTAppGroups`。MyTrime 会按 `ALTAppGroups` 中匹配 `com.my15sir.mytrime` 的项、其余 `ALTAppGroups` 项、`MyTrimeAppGroupIdentifier`（构建期来自 xcconfig）与默认值的顺序解析实际可用容器；主 App 的“关于”区会显示最终使用的分组。若解析失败，键盘会提示 App Group 不可用。
3. **TrollStore**：支持 TrollStore 的设备可直接安装该未签名 IPA（TrollStore 完成永久签名，不依赖 7 天重签）。
4. 安装后如系统提示“未受信任的开发者”，请到 **设置 › 通用 › VPN 与设备管理** 中信任对应开发者证书（AltStore/SideStore 通常自动处理）。

> “未签名”指未使用 Apple 证书签名：CI 会用 ad-hoc 签名（`codesign -s -`）把 App 与键盘扩展各自的 entitlements（含 App Group）嵌入二进制，供侧载工具读取并改写；打包脚本会校验两者 entitlements 均含 `group.com.my15sir.mytrime`。
>
> 未签名 IPA 不包含任何证书或描述文件；不承诺在未侧载/未信任的普通设备上可安装。若侧载工具改写了 Bundle ID，App 与扩展需一并重签名并保持两者 entitlements 中的 App Group 一致。

## 首次使用

1. 安装并打开 **MyTrime** 主 App，等待首页部署自动完成（状态显示“已就绪”）。首次部署需处理 38MB 共享数据并生成词库（`build/*.bin`），在旧设备上可能耗时数分钟；部署期间请保持 App 在前台，不要锁屏或强行退出。若中断，重新打开 App 会重试。
2. 进入 **设置 › 通用 › 键盘 › 键盘 › 添加新键盘…**，在“第三方键盘”中选择 **MyTrime**。
3. 点开 **MyTrime** 键盘条目，打开 **允许完全访问**。
4. 在任意输入框切换到 MyTrime 键盘即可使用。首次切换后系统可能提示“完全访问”，按提示确认。

### 为什么要“允许完全访问”

- iOS 的键盘扩展默认运行在受限沙盒内，**不能访问 App Group 共享容器**，也无法读取系统剪贴板。
- MyTrime 的方案、词库与已部署数据放在 App Group 容器中，键盘扩展必须依靠完全访问才能读取容器内已部署的 `Rime/` 配置、用户词库与构建产物，以及 App Group 中的设置。
- **不开启完全访问的影响**：扩展拿不到 App Group 容器，通常会在键盘内提示“App Group 不可用 / 请打开 MyTrime 完成部署”之类的状态而无法正常输入；剪贴板面板也会显示授权提示，且不会记录任何剪贴板内容。主 App 的部署与预览仍可正常使用。
- 完全访问仅用于：读取 Rime 引擎所需文件与 App Group 设置、在用户主动使用剪贴板面板时访问粘贴板、保存用户词频/方案选择。不会上传数据；没有联网上报逻辑。

### 方案切换与选项面板

- 打开任意输入框的 MyTrime 键盘，点击工具栏的**设置**按钮打开选项面板。
- 面板上方列出当前方案的二态开关（内部名映射为中文显示名：`ascii_mode`→中/英、`emoji`→Emoji、`full_shape`→全/半角、`ascii_punct`→中/英标点、`simplification`→简/繁、`traditionalization`→繁/简；未知名称原样显示），点按即可切换并立即影响输入；`accessibilityIdentifier` 仍为 `options.switch.<内部名>`。
- 面板下方列出可用方案（小鹤双拼、PY_c、虎码），选择后会切换方案并写回 App Group；`accessibilityIdentifier` 为 `options.schema.<方案 ID>`。
- 面板底部的“打开 MyTrime”按钮通过非官方响应链方式尝试打开主 App；若系统不允许（扩展禁止直接使用 `UIApplication.shared`），面板会提示“请从主屏幕打开 MyTrime”。

### 符号、计算器与剪贴板

- **符号/表情面板**：工具栏的符号按钮打开；底部有“返回键盘”和删除键。符号点击按 Rime 方案规则上屏，中文组字中会先提交首选或按符号类型清组字。
- **计算器**：工具栏计算器按钮打开，支持 `+ - × ÷`、括号、小数与自动补乘号；`=` 求值，`上屏` 把结果送入当前输入框，`返回键盘` 不改变文本。
- **剪贴板**：见下节。

### 剪贴板隐私说明

- 剪贴板历史**只在键盘拥有“允许完全访问”时记录**；没有完全访问时扩展不调用 `UIPasteboard.general`，面板只显示授权提示。
- 扩展会在键盘出现或文本变化时检查 `UIPasteboard.general.changeCount`，仅当用户复制了新内容才读取；**主动跳过**带 `org.nspasteboard.ConcealedType` 或 `org.nspasteboard.TransientType` 标记的内容（密码管理器等隐藏/临时内容不会被记录）。
- 历史最多保存 **50 条**，支持置顶与去重；存储位置为 App Group 容器根目录下的 `clipboard.json`（与 `Rime/` 同级，不进入 iCloud 或网络）。
- **清空方式**：打开剪贴板面板点击“清空”并确认，历史文件中的条目会被删除；卸载主 App/键盘或删除 App Group 容器也会清除该文件。
- 删除键、上屏与剪贴板操作均只影响本机；主 App 的键盘预览页不会读取系统剪贴板（测试使用注入的种子数据）。

## 已知限制

- **键盘扩展内存上限**：iOS 对键盘扩展有严格 jetsam 内存限制（公开资料约 48–77MB，随设备/系统浮动）。因此扩展内不做 `maintenance`/`deploy`，只在主 App 完成部署；最大词库 PY_c 的内存占用需在真机验证，若接近上限可能被系统终止。
- **首次部署耗时**：首次启动需从 38MB 共享数据构建 Rime 词库，旧设备可能需要数分钟，期间请保持前台；部署失败可重试，但不会在扩展内进行。
- **不支持导入外部布局 YAML**：当前只支持随仓库共享的三种方案与配色/符号数据；不兼容 Trime/Squirrel 的自定义布局 YAML，也不支持运行时导入外部方案文件。
- **“打开 MyTrime”按钮为非官方路径**：键盘扩展不能直接调用 `UIApplication.shared`，按钮通过响应链尽力查找可处理 `openURL:` 的对象；部分系统版本可能失败，此时请从主屏幕手动打开 MyTrime。
- 符号/表情面板与选项面板只处理共享数据中的预置内容；选项面板仅列出二态开关，暂不提供多选组 `options` 编辑。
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
- `ios/Scripts/package-ipa.sh`：生成未签名 IPA 并做读回校验。
- `ios/Scripts/gen-color-schemes.py`、`gen-symbol-panels.py`、`gen-app-icon.py`：由共享数据/Android 图标生成提交进仓库的 JSON 与 AppIcon，CI 会重新生成并 `git diff --exit-code`。

## 目录结构

```
ios/
├── project.yml                 # XcodeGen 工程定义（不手写 xcodeproj）
├── Config/Base.xcconfig        # Bundle ID、App Group、MARKETING_VERSION/CURRENT_PROJECT_VERSION
├── MyTrime/                    # 主 App（SwiftUI）：部署、方案、关于、键盘预览
│   └── Assets.xcassets/        # AppIcon（1024x1024 单尺寸，由 Android 图标生成）
├── MyTrimeKeyboard/            # 键盘扩展（UIInputViewController）
│   └── Resources/              # color_schemes.json / symbol_panels.json（生成物）
├── Packages/
│   ├── MyTrimeCore/            # 纯 Swift 核心：布局/配色/计算器/剪贴板/选项名/App Group 解析
│   ├── RimeBridge/             # ObjC++ 封装 librime C API → Swift RimeEngine/RimeSession
│   └── KeyboardUI/             # UIKit 键盘视图、候选栏、面板
├── Scripts/                    # build-librime.sh、package-ipa.sh、生成器脚本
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
- **V4 业务读回**：按阶段验收做业务级确认。P5 起需用户在真机上侧载未签名 IPA 并验证：首次部署耗时、扩展内存峰值、完全访问开关前后的降级行为、剪贴板隐私过滤以及浅色/深色界面。
