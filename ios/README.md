<!--
SPDX-FileCopyrightText: 2026 MyTrime contributors

SPDX-License-Identifier: GPL-3.0-or-later
-->

# MyTrime iOS

> **与 Android 版的关系**：这是同文输入法（Trime）Android 分支 MyTrime 的 iOS 移植版。iOS 版不是把 Android 工程搬进 Xcode，而是在 `ios/` 下独立实现一套原生的 Swift/SwiftUI/UIKit 主 App 与键盘扩展，共用同一套 Rime 引擎（librime 1.18.0）、同一份 `app/src/main/assets/shared/` 共享数据与相同的交互约定。Android 代码与子模块仍保留在仓库根目录，供共享数据与源码构建使用。

MyTrime iOS 采用 GPL-3.0-or-later 许可；第三方组件与 Rime 数据的许可见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。

## 功能概览

P0–P10 已实现并使用原生代码交付（P6 为个人自用精简 + 扩展注册诊断；P8 改为构建期预编译词库；P9 完成打字手感/视觉打磨与键盘内剪贴板/常用语；P10 改为安卓 `mytrime.trime.yaml` 主题驱动的键盘布局、手势与按键配色）：

- **键盘与输入**（P3 / P9 / P10）
  - **安卓主题驱动布局**：构建期由 `ios/Scripts/gen-keyboard-layouts.py` 从共享 `mytrime.trime.yaml` 的 `preset_keyboards` 与 `preset_keys` 生成 `keyboard_layouts.json`（主键盘 `default` + iOS 专用数字页 `number`：数字、`+ - * /`、`，@ 。` 与退格/返回/空格/换行，长按 `+ - * / ， 。 @` 依次输入 `= % () ！ ？ . :`（`()` 成对上屏，光标在括号内）；数字输入框内 `，。` 自动为半角）；竖屏总高保持 260pt（候选栏 44 + 键盘 216，4 行每行 54pt、按键可见高 48pt、横向间隙 4、纵向间隙 6、圆角 12、无阴影）。
  - **完整按键手势**：支持长按（0.3s）、四向滑动（阈值 20pt，抬手触发、滑回取消）、退格长按 0.3s 后每 0.03s 连删与左滑清空编码、空格横滑每 8pt 移动光标与长按切换中英文、成对符号（`""`、`''`、`[]`、`()`、`{}`）上屏后光标自动左移一格、日期/时间快捷插入、剪切/复制/粘贴（无完全访问权限时弹出提示且不触碰剪贴板）、`g` 键下滑收起键盘、Shift 组字中切换为「取消」清空编码。
  - **自定义按键强调色与深浅色适配**：`gen-color-schemes.py` 收录布局引用的自定义色名（红色退格、蓝色回车等），深色方案未定义的普通键使用高对比度深色色板，强调色沿用默认方案值。
  - **输入框类型自适应**：根据宿主 `UIKeyboardType` 在数字/邮箱/URL 输入框自动切到数字页或 `ascii_mode`，返回普通输入框时恢复原有中英状态与主键盘。
  - 横向滚动候选栏（预编辑行 + 候选行分离不裁切，并承接编辑权限/选区等 2 秒临时提示）、空格选首选上屏、点选候选、回车交给 Rime 的 scheme editor。
  - 多点触控与键间热区归近、Shift/CapsLock（中英文模式均可用，中文模式下大写字母直接上屏，长按或双击 Shift 锁定大写）、地球键（系统要求时从空格缩宽 10% 插入）、顶排不遮手指的面板覆盖层按键气泡（滑动实时预览目标动作）、SF Symbols 功能键与触感反馈；支持 iPhone 横屏与 iPad 高度/最大宽度 900pt 居中适配。
  - 独立 `RimeBridge`（ObjC++）封装 librime C API；Lua / octagram / predict 三个插件随引擎静态链接。
  - 主 App 内提供“键盘预览”页，用同一套 `KeyboardView` / `InputController` 验证输入链路。
- **数据与预编译词库**（P2 / P6 / P8）
  - 词库在**构建期**用 librime 预编译：CI 运行 `ios/Scripts/prebuild-rime-data.sh`，产出 `build/`（schema、`.prism.bin`、`.table.bin` 等），随 IPA 放进主 App 的 `RimeShared/build/`。主 App 与键盘都**不再部署**，直接加载预编译产物（librime `prebuilt_data_dir`），也不依赖 App Group。
  - iOS 专用精简数据集：构建期由 `ios/Scripts/assemble-rime-data.sh` 按**白名单**从 `app/src/main/assets/shared/` 取子集（小鹤双拼 + 虎码两套方案、`pinyin_simp.dict.yaml`、`tigress*.dict.yaml`、`symbols.yaml`、`rime.lua`、`opencc/`），再用 `ios/RimeData/` 的同名文件覆盖（`default.yaml`、`double_pinyin_flypy.schema.yaml`、`tigress.schema.yaml`；两套方案默认将 `emoji` 开关设为 `reset: 0`，候选默认不含表情但保留滤镜）；若 `ios/build/rime-prebuilt/` 存在则复制为 `RimeShared/build/`。产物为 App bundle 内的只读 `RimeShared/`。**不再包含** `PY_c.*` 与 `mytrime.trime.yaml`。
  - 内置方案：小鹤双拼（`double_pinyin_flypy`，默认）与虎码（`tigress`，反查走小鹤双拼，`` ` `` 前缀）；方案切换保存在 App Group，不可用时回退扩展自身 `UserDefaults`。
  - 拼音词库 `mytrime_pinyin`：雾凇拼音（iDvel/rime-ice，约 92 万词条，构建期由 `ios/Scripts/fetch-rime-ice.sh` 按固定提交下载并校验）+ 原 `pinyin_simp`；App 内只含编译后的 `.bin`。
- **工具栏、剪贴板/常用语与符号/表情面板**（P4 / P6 / P9）
  - 紧凑 8 键工具栏：高频在左，依次为 `中/En`（中英切换）、`粘`（粘贴：系统剪贴板文字直接上屏，需「允许完全访问」）、`剪`（剪贴板历史）、常用语、`符`（符号面板）；右侧为 `表情`（表情面板）、方案键（小鹤双拼→“鹤”、虎码→“虎”循环切换）、`收起`；中间空位在刚复制文本的 20 秒内展示剪贴板快捷条，一键上屏或关闭。
  - **键盘内设置**（0.5.0）：长按 `中/En` 打开，修改立即生效并保存在键盘扩展自己的沙盒，覆盖安装后保留（删除 App 会一并清除；主 App 预览页的设置与实际键盘互不相通）。可改：工具栏按钮的显隐、顺序与文字（`中/En` 不可隐藏，`中/En` 与方案键不可改名）；数字页七个符号键的点按与长按；26 个字母键与 `，` `。` 的长按；长按触发时间（0.2–0.5 秒）；按键震动；恢复默认。列表里没有的内容可先复制，再用「从剪贴板填入」（需「允许完全访问」）。
  - 剪贴板与常用语各有独立按钮和面板：
    - **剪贴板历史**：需开启「允许完全访问」才能读取系统剪贴板（未开启时显示引导提示，绝不触碰 `UIPasteboard`）；自动过滤密码管理器/临时/自动生成内容，单条超 5000 字符截断，非置顶上限 50 条；支持点击上屏、左滑置顶/收藏/删除与二次确认清空非置顶。
    - **常用语**：不依赖「允许完全访问」，始终可用，上限 500 条；支持从剪贴板按行导入（`+`）、在剪贴板里左滑收藏、置顶、拖动排序与左滑删除。
    - **沙盒隔离**：由于免费签名无 App Group，剪贴板历史与常用语 JSON 仅保存在键盘扩展自身沙盒（`Application Support/MyTrime/`），**主 App 看不到键盘内的数据**（主 App 预览页使用主 App 自己的同名目录）。
  - 符号面板与表情面板分开：符号面板默认打开「常用」（历史为空时自动补齐 30 个默认常用符号），后接中文、英文、数学、特殊、列表、单位、符号表等 Tab；表情面板独立入口，包含「表情」「全部」「颜文字」「最近」四个 Tab；两类面板的历史分别持久化并自动迁移旧混合历史。
- **主 App 与诊断**（P5 / P6 / P8）
  - 主页：词库区（内置预编译词库文件数与总大小、librime 版本、引擎是否就绪/失败原因）、启用键盘步骤、键盘预览、诊断区、关于。已移除部署流程与“输入方案”选择区（键盘上已有鹤/虎键）。
  - 诊断区逐行显示：键盘扩展是否随 App 打包（`.appex` 的 Bundle ID / 扩展点）、扩展 Bundle ID 与主 App 前缀校验、预编译词库文件数/是否存在（`diagnostics.prebuilt`）、实际 App Group 与容器可写性、侧载工具写入的 `ALTAppGroups`、签名中的 App Group（P7，从可执行文件 entitlements / `embedded.mobileprovision` 读到的真实分组）与按序尝试过的候选，并支持一键“复制诊断信息”。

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
   - 侧载工具重签名会把 App Group 改写成带 Team ID 的标识；AltStore / SideStore 会同时把真实分组写入 Info.plist 的 `ALTAppGroups`，但 **Sideloadly 不会写 `ALTAppGroups`**，还会给主 App / 扩展的 Bundle ID 加上 Team 后缀（如 `com.my15sir.mytrime.BXXASHN5CG`），免费账号签名甚至根本没有 App Group。因此 MyTrime 会直接从**进程自身的签名**读取真实 App Group：先读 `embedded.mobileprovision`（扩展 bundle 内没有时回退到主 App 的）里的 `Entitlements`，再扫自身可执行文件末尾 1MB 的 codesign entitlements（ad-hoc 签名即嵌在尾部），主 App 与键盘扩展走同一套解析。候选顺序为：签名中匹配 `com.my15sir.mytrime` 的分组 → 签名中的其余分组 → `ALTAppGroups`（匹配项优先）→ 由 Bundle ID 推导的 `group.<Bundle ID>`（扩展 ID 先去掉 `.keyboard` 后缀）→ `MyTrimeAppGroupIdentifier`（构建期来自 xcconfig）→ 默认常量，去重保序，逐个探测可用容器；主 App 的“关于”区会显示最终使用的分组。**词库不依赖 App Group**（随 App 打包的预编译 `RimeShared/build/`）；App Group 不可用时不再报错，键盘用户词库与方案选择回退到扩展自己的沙盒。
3. **TrollStore**：支持 TrollStore 的设备可直接安装该未签名 IPA（TrollStore 完成永久签名，不依赖 7 天重签）。
4. 安装后如系统提示“未受信任的开发者”，请到 **设置 › 通用 › VPN 与设备管理** 中信任对应开发者证书（AltStore/SideStore 通常自动处理）。

> “未签名”指未使用 Apple 证书签名：CI 会用 ad-hoc 签名（`codesign -s -`）把 App 与键盘扩展各自的 entitlements（含 App Group）嵌入二进制，供侧载工具读取并改写；打包脚本会校验两者 entitlements 均含 `group.com.my15sir.mytrime`。
>
> 未签名 IPA 不包含任何证书或描述文件；不承诺在未侧载/未信任的普通设备上可安装。若侧载工具改写了 Bundle ID，App 与扩展需一并重签名并保持两者 entitlements 中的 App Group 一致。

### 找不到键盘（设置 › MyTrime 里没有“键盘”项）

“App 能装但系统里看不到键盘”几乎都发生在侧载环节，先在主 App 首页底部的**诊断**区对照：

1. **键盘扩展是否随 App 打包**：诊断区应显示 `com.my15sir.mytrime.keyboard（com.apple.keyboard-service）`。若显示“未找到键盘扩展（侧载工具可能移除了扩展）”，说明侧载工具重签名时把 `PlugIns/MyTrimeKeyboard.appex` 删掉了 —— **Sideloadly 等工具里不要勾选“移除扩展 / Remove app extensions / Remove PlugIns”一类选项**，重新签名并安装。
2. **扩展 ID 与主 App 是否匹配**：扩展 Bundle ID 必须等于 `<主 App Bundle ID>.keyboard`（默认 `com.my15sir.mytrime.keyboard`）。诊断区标红“扩展 ID 与主 App 不匹配，系统不会注册键盘”时，说明侧载工具改写了主 App 或扩展的 Bundle ID 使其失去前缀关系 —— 改回默认 Bundle ID 或保持两者前缀一致后**重新签名安装**。
3. **预编译词库是否存在**：诊断区 `预编译词库` 行应显示“N 个文件”。若显示“缺失”，说明 IPA 打包不完整（缺少 `RimeShared/build/`），请重新下载/安装；键盘也会提示“键盘词库缺失，请重新安装 MyTrime”。
4. **App Group（可选）**：免费账号侧载没有 App Group 属正常现象，不再影响中文输入；诊断区仍显示解析到的分组、`签名中的 App Group` 与 `尝试过的候选` 供参考。若将来需要 App 与键盘共享用户词库，再用付费账号或支持 App Group 的侧载方式签名。
5. 仍看不到时：删除设备上的旧 App（含旧扩展）后重新安装；重启一次设备让系统重新扫描键盘扩展；确认“设置 › 通用 › 键盘 › 键盘 › 添加新键盘”里是否出现 MyTrime。
6. 排查时可点诊断区的**复制诊断信息**，把内容贴到 issue 里。

## 首次使用

1. 安装后无需等待部署：打开 **MyTrime** 主 App 即可看到“词库”区（内置预编译词库文件数与总大小、librime 版本、引擎状态）；引擎加载完成后状态显示“已就绪”。
2. 进入 **设置 › 通用 › 键盘 › 键盘 › 添加新键盘…**，在“第三方键盘”中选择 **MyTrime**。
3. “允许完全访问”**不再是必需**：不开也能正常输入中文（词库随 App 打包在 `RimeShared/build/`，用户词库保存在扩展自己的沙盒）。开启后，将来的用户词库可以在 App 与键盘间共享（需要 App Group 可用）。
4. 在任意输入框切换到 MyTrime 键盘即可使用。

### 关于“允许完全访问”

- iOS 的键盘扩展默认运行在受限沙盒内，不能访问系统剪贴板或 App Group 共享容器。
- MyTrime 的中文词库是**构建期预编译**并随 App 打包在 `RimeShared/build/`，主 App 与键盘都直接从 App bundle 加载，不依赖 App Group，也不需要预先部署。
- **不开启完全访问也能用中文与常用语**：键盘使用扩展自己的 `Application Support/Rime` 作为用户目录（用户词频、方案选择、常用语都保存在扩展沙盒内）。
- 开启完全访问的作用：允许键盘读取系统剪贴板以提供剪贴板历史、工具栏快捷条与常用语“从剪贴板导入”（自动跳过密码管理器标记的隐藏/临时内容）；数据仅存在键盘扩展本地沙盒，主 App 看不到，不会联网上传。

### 方案切换

- 工具栏的方案键显示当前方案短名：小鹤双拼→**鹤**、虎码→**虎**（`accessibilityIdentifier` 为 `toolbar.schema`）。
- 点击方案键在 `schema_list` 的方案间循环切换（小鹤双拼 ↔ 虎码），并把选择写回 App Group 的 `selectedSchemaId`（App Group 不可用时写扩展自身 `UserDefaults`），下次拉起键盘沿用。
- 主 App 首页不再提供“输入方案”选择区（键盘上已有鹤/虎键）。
- 虎码方案支持反查：`` ` `` 前缀 + 小鹤双拼编码（例如 `` `nihc `` 查“你好”），候选带“〔双拼〕”提示。

### 符号与表情面板

- 工具栏的 `符` 按钮打开符号面板（默认展示「常用」，含 30 个默认常用符号补齐），`表情` 按钮打开独立的表情面板（默认展示「表情」，另含「全部」「颜文字」「最近」）；两者互不混入对方的 Tab，底部均有“返回键盘”和删除键。符号点击按 Rime 方案规则上屏，中文组字中会先提交首选或按符号类型清组字。

## 已知限制

- **键盘扩展内存上限**：iOS 对键盘扩展有严格 jetsam 内存限制（公开资料约 48–77MB，随设备/系统浮动）。因此词库在构建期预编译，主 App 与扩展都只做轻量 `setup`，不做 `maintenance`/`deploy`；P6 精简数据集（去掉 PY_c 全拼词库）后内存压力显著下降，真机峰值仍需实测。
- **词库体积**：预编译产物（`RimeShared/build/`）会增大 IPA 体积；安装后无需等待部署，加载即可用。
- **不支持导入外部布局 YAML**：当前只支持随仓库共享的两套方案（小鹤双拼、虎码）与配色/符号数据；不兼容 Trime/Squirrel 的自定义布局 YAML，也不支持运行时导入外部方案文件。
- **已移除的功能**：计算器、选项面板（P6 个人自用精简）。方案切换由工具栏方案键循环完成，方案开关（如全角/Emoji）不再提供界面入口。剪贴板历史与常用语已于 P9 在键盘内重新交付。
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
3. **预编译词库**（Release 打包前必须执行；需要已启动的 iPhone 模拟器 UDID）：
   ```sh
   bash ios/Scripts/prebuild-rime-data.sh <simulator-udid>
   ```
   产出 `ios/build/rime-prebuilt/`；脚本内部会分别起两个进程运行 `PrebuildTests/testExportPrebuiltData`（部署并导出预编译 `build/`）与 `PrebuildTests/testPrebuiltRuntime`（全新进程以预编译产物为 `prebuilt_data_dir`/`staging_dir` 直接加载校验，不调用 deploy）。
4. **打包未签名 IPA**（XcodeGen + Release 真机构建 + 读回校验 + IPA 组装，脚本会输出 `SHA-256`）：
   ```sh
   bash ios/Scripts/package-ipa.sh
   ```
   生成 `ios/build/ipa/MyTrime-<版本>-unsigned.ipa` 与 `.sha256`；版本号来自 `ios/Config/Base.xcconfig` 的 `MARKETING_VERSION`。Release 构建脚本会导出 `MYTRIME_REQUIRE_PREBUILT=1`，缺少 `ios/build/rime-prebuilt/` 即失败。脚本会用 `unzip`、`lipo`、`otool -l` 与 `PlistBuddy` 检查二进制、共享数据、`RimeShared/build/`（schema 与 `.prism.bin`）、平台/最低系统版本与扩展 `NSExtension` 字段，任一不满足即失败。
5. **Linux 本机测试核心包**（无 Xcode 时）：
   ```sh
   cd ios/Packages/MyTrimeCore
   swift test
   ```
   `MyTrimeCore` 纯 Swift、无 UIKit，Linux 可跑单测；iOS 模拟器与 UI 测试由 GitHub Actions `ios-ci.yml` 执行。

常用脚本：
- `ios/Scripts/build-librime.sh`：交叉编译 librime + 插件为 `CRime.xcframework`，带缓存可复用。
- `ios/Scripts/assemble-rime-data.sh <dst>`：按白名单从 `app/src/main/assets/shared/` 组装精简数据集，并用 `ios/RimeData/` 覆盖同名文件；若 `ios/build/rime-prebuilt/` 存在则复制为 `<dst>/build/`（`MYTRIME_REQUIRE_PREBUILT=1` 时缺失即失败）；`project.yml` 的构建脚本与 CI 集成测试共用它。
- `ios/Scripts/prebuild-rime-data.sh <simulator-udid>`：CI/发布用 librime 预编译词库到 `ios/build/rime-prebuilt/`，并用全新进程验证预编译产物可直接加载。
- `ios/Scripts/package-ipa.sh`：生成未签名 IPA 并做读回校验（含精简数据集清单、`RimeShared/build/` 预编译产物与“不含 PY_c”断言）。
- `ios/Scripts/gen-color-schemes.py`、`gen-symbol-panels.py`、`gen-app-icon.py`：由共享数据/Android 图标生成提交进仓库的 JSON 与 AppIcon，CI 会重新生成并 `git diff --exit-code`。

## 目录结构

```
ios/
├── project.yml                 # XcodeGen 工程定义（不手写 xcodeproj）
├── Config/Base.xcconfig        # Bundle ID、App Group、MARKETING_VERSION/CURRENT_PROJECT_VERSION
├── MyTrime/                    # 主 App（SwiftUI）：词库、诊断、关于、键盘预览
│   └── Assets.xcassets/        # AppIcon（1024x1024 单尺寸，由 Android 图标生成）
├── MyTrimeKeyboard/            # 键盘扩展（UIInputViewController）
│   └── Resources/              # color_schemes.json / symbol_panels.json（生成物）
├── Packages/
│   ├── MyTrimeCore/            # 纯 Swift 核心：布局/配色/方案循环/诊断格式化/App Group 解析
│   ├── RimeBridge/             # ObjC++ 封装 librime C API → Swift RimeEngine/RimeSession
│   └── KeyboardUI/             # UIKit 键盘视图、候选栏、面板
├── RimeData/                   # iOS 专用覆盖文件（default.yaml、double_pinyin_flypy.schema.yaml、tigress.schema.yaml）
├── Scripts/                    # build-librime.sh、assemble-rime-data.sh、prebuild-rime-data.sh、package-ipa.sh、生成器脚本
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
- **V4 业务读回**：按阶段验收做业务级确认。P5 起需用户在真机上侧载未签名 IPA 并验证：扩展内存峰值、完全访问开关前后的降级行为以及浅色/深色界面；P6 起另需读回诊断区（扩展是否打包 / Bundle ID 前缀 / App Group 可写性）与侧载后键盘是否出现在“设置 › MyTrime”；P8 起需读回诊断区 `预编译词库` 行、无 App Group 的免费账号侧载下中文输入与 `engine.status` 就绪状态。
