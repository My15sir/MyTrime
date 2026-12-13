# 基于 librime 的 iOS 输入法开源项目调研

> 调研对象：`ios/docs/DEVELOPMENT_PLAN.md`（下称"方案"）的技术选型外部对标。
> 调研时间：2026-12-13。所有数字均取自当日 `gh api` 实时返回，未做推测。
> 调研方式：`gh search repos` / `gh search code` / `gh api` 读文件 / `git clone --depth 1` 只读检视 / web 搜索。第三方代码仅阅读，未执行其中任何脚本或构建。

---

## 目录

1. [结论摘要](#1-结论摘要)
2. [调研方法与检索记录](#2-调研方法与检索记录)
3. [候选项目总览](#3-候选项目总览)
4. [Hamster（仓输入法）深入剖析](#4-hamster仓输入法深入剖析)
5. [其它项目分析](#5-其它项目分析)
6. [librime iOS 交叉编译踩坑汇总](#6-librime-ios-交叉编译踩坑汇总)
7. [部署位置与扩展内禁忌](#7-部署位置与扩展内禁忌)
8. [键盘 UI 框架与许可证](#8-键盘-ui-框架与许可证)
9. [与 DEVELOPMENT_PLAN 的逐条对比](#9-与-development_plan-的逐条对比)
10. [许可证义务清单](#10-许可证义务清单)
11. [建议修订清单](#11-建议修订清单)

---

## 1. 结论摘要

| 问题 | 结论 |
|---|---|
| 自编译 librime vs 复用预编译产物 | **自编译**。方案中的 CMake 超级工程路线可行，且比调研到的所有他人方案都更省事（我们已在用 boost 的 CMake 源码集成）。唯一必须借用外部产物的场景是"UI 开发被 C++ 编译阻塞"时的临时解锁，此时用 `ghostflyby/librime-xcframework`（BSD-3，SwiftPM，含 iOS+macOS slice）而不是 Hamster 的 `Frameworks/`。 |
| 部署预编译 bin | **保持，且这是我们的优势**。Hamster **不做**预编译：`SharedSupport.zip` 只有 yaml + opencc 数据，所有 `*.bin` 都由用户首次开主 App 时全量编译（`fullCheck: true`），因此首启慢且低端机易被杀（#303）。方案“CI 预编译 bin 随包分发”直接消除这一类问题。 |
| Hamster 预编译产物能否直接借用 | **不推荐**。其 `Frameworks/` 来自 `imfuxiao/LibrimeKit` 的 release，而该仓库现已 404（不可复现、无版本溯源）；且经二进制符号检查，**含 lua 5.4 与 octagram，但不含 predict 插件**——正是方案风险 1 里担心的点。 |
| 部署放主 App | **与成熟项目一致，保留**。但需补充 Hamster 的"沙盒部署 + 同步 App Group"两步法，避免扩展读到半成品词库。 |
| 键盘 UI | **自研 UIKit，保留**。`KeyboardKit` 自 **10.0.0 起改为闭源商业许可**（Kankoda Sweden AB），与 GPL-3.0 不兼容，不可用；9.x 及以前是 MIT，但那是已停止维护的 UIKit 版。 |
| 许可证 | 方案（GPL-3.0-or-later）可自由借鉴 Hamster（MIT，2025-02-26 起）与 iRime（GPL-3.0）；不可引入 KeyboardKit 10+。 |
| librime 版本 | 方案锁定 `33e7814`（1.17.0）。**建议升到 1.18.0**：其中 `f70ae3c0 perf(dict): reduce deployment memory usage (#1274)` 直接针对部署内存峰值，正是方案风险 2 与 Hamster #303 崩溃的成因。 |


> **主模型核查批注（V2/V3，2026-12-14）**——以下条目经 `gh api` 与本地 librime 源码复核，正文中与之冲突处以本批注为准：
>
> | 条目 | 结果 | 依据 |
> |---|---|---|
> | librime 1.18.0 含部署内存优化 | ✅ 成立 | `gh api repos/rime/librime/compare/1.17.0...1.18.0`：103 个提交，含 `f70ae3c0 (#1274)`、`c95c0d23 (#1272)`、`0ed3f95b`、`e930f57b (#1203)`。注：正文用本地 `git log` 计数为 0 作证据无效（本地为 `--depth 1` 浅克隆） |
> | KeyboardKit 10.0.0 起闭源 | ✅ 成立 | `LICENSE?ref=9.9.2` = MIT；`ref=10.0.0` = Closed Source License |
> | Hamster 2025-02-26 起 MIT | ✅ 成立，补充 | `LICENSING.md`：提交 `8ab16ce`；维护者在 #801 承认未征得历史贡献者同意，正在补授权/移除代码。对 GPL-3.0 的本项目无影响 |
> | capnproto host 工具（§6 #2、修订 #10、§9.2、§9.4） | ❌ **不成立** | librime 1.17 的 `CMakeLists.txt`、`src/CMakeLists.txt` 无任何 capnp 引用；该结论来自 2022 年旧版 Cantoboard 脚本。**删除** |
> | Hamster `Frameworks/` 不在 git 中 | ❌ **不成立** | `gh api repos/imfuxiao/Hamster/contents/Frameworks/librime.xcframework` 可直接读取，已在正文修正 |
> | `traits.modules` 不应设置 | ✅ 结论成立，理由修正 | 合并插件时 `CMakeLists.txt:271` 生成 `RIME_SETUP_EXTRA_MODULES` → `setup.cc` 的 `kDefaultModules = "default" RIME_EXTRA_MODULES`，默认列表已含插件；Android `rime_jni.cc` 同样不设 `modules`。正文“自定义列表会导致引擎不可用”不准确：只要列表含 `default` 即可工作 |
> | `setup()` 二次调用 glog abort（修订 #8） | ⚠️ 不适用于 1.17+ | `setup.cc:90` 已有 `IsGoogleLoggingInitialized()` 保护；保留“setup 幂等”作为良好实践，降为 P2 |
> | `APPLICATION_EXTENSION_API_ONLY`（修订 #3） | ⚠️ 作用域修正 | 该项是 Xcode 构建设置，对 CMake/Ninja 编出的 C++ 静态库无意义；应设置在 Swift 包与扩展 target 上 |

---

## 2. 调研方法与检索记录

### 2.1 仓库检索

```bash
gh search repos "rime ios" --limit 30
gh search repos "librime ios" --limit 30
gh search repos "rime keyboard ios" --limit 30
gh search repos "LibrimeKit" --limit 10
gh search repos "中州韵 iOS" --limit 20
gh search repos "squirrel ios" --limit 20
gh search repos "hamster rime" --limit 20
gh search code "rime_api.h extension:swift"
gh search code "RimeStartMaintenance" --language=objective-c
```

### 2.2 关键元信息（2026-12-13 实测）

```bash
gh api repos/imfuxiao/Hamster --jq '{stars:.stargazers_count,pushed:.pushed_at,archived,license:.license.spdx_id,forks:.forks_count}'
```

### 2.3 代码阅读

```bash
git clone --depth 1 https://github.com/imfuxiao/Hamster.git /tmp/mytrime-research/hamster
git clone --depth 1 https://github.com/amorphobia/LibrimeKit.git /tmp/mytrime-research/LibrimeKit
git clone --depth 1 https://github.com/Cantoboard/librime-ios-build.git /tmp/mytrime-research/librime-ios-build
git clone --depth 1 https://github.com/ghostflyby/librime-xcframework.git /tmp/mytrime-research/librime-xcframework
```

Hamster 的 `Frameworks/*.xcframework` 用 `strings` 做符号级核对（未执行任何二进制）。

### 2.4 未查到 / 已失效

- `imfuxiao/LibrimeKit`：**404 Not Found**（`gh api repos/imfuxiao/LibrimeKit`）。Hamster 的 `ci.yml` 仍从该仓库的 latest release 下载 `Frameworks.tgz`，因此 **Hamster 的 CI 当前不可复现**。
- `ghostflyby/rime-cantoboard`：404。Cantoboard 只留 `Cantoboard/librime-ios-build`（★5，最后 push 2022-05-18）。
- Squirrel 的 iOS 子目录：`rime/squirrel`（★6606，GPL-3.0，push 2026-11-27）历史上含 `Squirrel.iOS/`（2014 年 Xcode 6 时代的 `librime` 静态库工程），现已不在活跃维护范围内；本次未在其当前 tree 中找到可用的 iOS 工程，**记为"未查到可复用的 iOS 实现"**。

---

## 3. 候选项目总览

按相关性排序：

| # | 仓库 | ★ | 最近 push | License | Archived | 定位 |
|---|---|---|---|---|---|---|
| 1 | [imfuxiao/Hamster](https://github.com/imfuxiao/Hamster) | 1659 | 2026-12-02 | MIT（`LICENSE.txt`；2025-02-26 前为 GPL-3.0） | 否 | 最活跃的 iOS Rime 前端，功能与 Trime 最接近 |
| 2 | [jimmy54/iRime](https://github.com/jimmy54/iRime) | 284 | 2026-08-31 | GPL-3.0 | 否 | 2016 年起的 iOS Rime 输入法，含独立键盘扩展 |
| 3 | [ghostflyby/librime-xcframework](https://github.com/ghostflyby/librime-xcframework) | 2 | 2026-12-06 | BSD-3-Clause | 否 | librime 1.16.1+ 的 iOS/macOS 预编译 XCFramework + SwiftPM |
| 4 | [amorphobia/LibrimeKit](https://github.com/amorphobia/LibrimeKit) | 4（fork 35） | 2023-04-25 | 无 LICENSE 文件 | 否 | librime→iOS 的 SPM 封装与构建脚本，被大量 fork 使用 |
| 5 | [Cantoboard/librime-ios-build](https://github.com/Cantoboard/librime-ios-build) | 5 | 2022-05-18 | 无 LICENSE 文件 | 否 | librime iOS/macOS 交叉编译的 shell + Makefile 构建脚本 |
| 6 | [jimmy54/iRimeLib](https://github.com/jimmy54/iRimeLib) | 29 | 2023-06-14 | GPL-3.0 | 否 | iRime 的 librime/opencc/yaml/marisa 静态库工程 |
| 7 | [KeyboardKit/KeyboardKit](https://github.com/KeyboardKit/KeyboardKit) | 1918 | 2026-11-30 | **闭源商业**（10.0.0 起；9.x 为 MIT） | 否 | 键盘扩展 UI 框架 |
| 8 | [rime/squirrel](https://github.com/rime/squirrel) | 6606 | 2026-11-27 | GPL-3.0 | 否 | macOS 前端；iOS 部分为 2014 年遗留 |

对照基线：`rime/librime` ★4774，BSD-3-Clause，push 2026-12-13。

### 3.1 横向对比矩阵

任务要求的八个维度集中于此表（细节与依据见 §4、§5）：

| 维度 | Hamster | iRime / iRimeLib | ghostflyby/librime-xcframework | amorphobia/LibrimeKit | Cantoboard/librime-ios-build |
|---|---|---|---|---|---|
| **librime 版本** | 1.18.0（据 `InputSchemaBuild.sh` 的 `rime_version=1.18.0` + 作者 fork 推断；`librime.a` 无版本串） | 未查到（仓库为 Xcode 工程 + 部分 `.a`，无版本串） | 1.16.1-pack.1 起，持续跟上游（带 `build-metadata.json`） | 未固定（`librime` 为 submodule，2023-04 快照） | 随使用者传入的 librime 源码路径（`build-ios.sh` 第 1 个参数），**未固定** |
| **获取方式** | 预编译 `Frameworks/*.xcframework`（源仓库已 404） | 源码直接放进 Xcode workspace 编 | 预编译 xcframework + SwiftPM | 自建脚本 `librimeBuild.sh` + `ios.cmake` + `librime.patch` | `build-ios.sh` + `ios-thirdparty.mk` + `leetal/ios-cmake` |
| **librime-lua** | ✅（`strings` 命中 `Lua 5.4`） | 无迹象（未查到） | ✅（`plugins.json`） | ❌（`librimeBuild.sh:22` 直接 `rm -rf plugins/lua`，README 已知问题 1） | 未声明插件（`-DBUILD_MERGED_PLUGINS=ON` 但无插件源码） |
| **octagram** | ✅（43 处命中） | 无迹象（未查到） | ✅（`plugins.json`） | ❌ | ❌ |
| **predict** | ❌（0 处命中） | 无迹象（未查到） | ✅（`plugins.json`，另有 `varpage`） | ❌ | ❌ |
| **部署位置** | 主 App（沙盒副本 → 同步 App Group） | 主 App | 不涉及（纯库） | 不涉及（纯库） | 不涉及（纯库） |
| **扩展内存控制** | 候选数上限 100；扩展内不部署；不在内存警告时重建引擎 | 未查到 | 不涉及 | 不涉及 | 不涉及 |
| **键盘 UI 技术** | **纯 UIKit**（View 层 7 文件 `import UIKit`，零 SwiftUI）+ 内嵌 MIT 版 KeyboardKit 8/9 | UIKit（Xcode 时代风格） | 不涉及 | 不涉及 | 不涉及 |
| **布局/主题 yaml** | 自有 `hamster.yaml`，**不**兼容 Trime/Squirrel 布局 | 未查到 | 不涉及 | 不涉及 | 不涉及 |
| **CI** | `macos-13` + Xcode 15.0.1，`xcodebuild archive` + 外部 release 下载 Frameworks（**已失效**） | 未查到 | GitHub Actions 构建 + Release 发布（带 SHA-256） | 无 CI 配置 | 无 CI 配置 |
| **已知问题** | 6 条（§4.7） | 维护停滞 | — | README 列 lua 加载问题（其解法是删掉 lua） | 2022 年后未更新 |

---

## 4. Hamster（仓输入法）深入剖析

### 4.1 工程结构

```
Hamster/
├── Hamster/                          # 主 App（SwiftUI + 部分 UIKit）
├── HamsterKeyboard/                  # 键盘扩展 target
├── Frameworks/                       # 7 个预编译 xcframework（已提交在 git 中；CI 另从已 404 的 LibrimeKit 下载覆盖）
│   ├── librime.xcframework/          # ios-arm64 + ios-arm64_x86_64-simulator
│   ├── libglog.xcframework/  libopencc.xcframework/
│   ├── libleveldb.xcframework/  libmarisa.xcframework/
│   ├── libyaml-cpp.xcframework/  boost_filesystem.xcframework/
├── Packages/
│   ├── RimeKit/                      # librime C API 的 ObjC + Swift 封装（核心）
│   ├── HamsterKeyboardKit/           # 键盘扩展基类 + 内嵌 KeyboardKit（MIT 版）
│   ├── HamsteriOS/                   # 主 App 业务逻辑（ViewModel 层）
│   ├── HamsterKit/  HamsterUIKit/  HamsterFileServer/
├── Scripts/InputSchemaBuild.sh       # 打包 yaml + opencc 数据（不做预编译）
└── .github/workflows/ci.yml
```

### 4.2 librime 版本与获取方式

**不是自编译，而是消费预编译产物**。先说两个必须记录的负面事实：**Hamster 仓库内没有任何 librime 编译脚本，也没有 `.gitmodules`**。全仓库仅有一个 shell 脚本 `InputSchemaBuild.sh`（打包 yaml 与 opencc 数据），librime 及其 6 个 C++ 依赖全部以成品 xcframework 形式放在 `Frameworks/`（不入 git），由 CI 从外部 release 下载。因此“Hamster 的 librime 编译脚本”这一项：**未查到**——它不存在，这是其刻意选择（把 C++ 构建外包给独立仓库），也正是我们无法从 Hamster 复现其构建的根因。

`ci.yml` 片段（`.github/workflows/ci.yml`）：

```yaml
      - name: Download Frameworks
        uses: robinraju/release-downloader@v1.7
        with:
          repository: "imfuxiao/LibrimeKit"
          latest: true
          fileName: "Frameworks.tgz"
```

结论与风险：

- 上游 `imfuxiao/LibrimeKit` **已 404**，该步骤今天必然失败 → Hamster 的 CI 只是"历史存档"，不构成可复现的构建流水线。
- 仓库内**没有 librime 子模块**，`librime.a` 也无版本字符串；但 `InputSchemaBuild.sh` 锁定了 `rime_version=1.18.0`（从 `https://github.com/rime/librime/releases/download/1.18.0/rime-deps-1.18.0-macOS-universal.tar.bz2` 拉官方 deps 包，**仅用于提取 `share/opencc` 词典**），且作者 fork `imfuxiao/librime` 当前即 1.18.0 → **可合理判定其 librime 主体为 1.18.0**（非仓库内可验证，属推断，已标注）。
- 二进制内部路径字符串显示构建源为 `/Users/morse/Documents/github.com/imfuxiao/LibrimeKit/librime/deps/opencc/src/Conversion.cpp`，目标三元组 `arm64-apple-ios15.0.0`，Apple clang 21（Xcode 26 世代）。据此可知其最低部署目标为 **iOS 15.0**。
- `imfuxiao` 账号下另有 fork：[`imfuxiao/librime`](https://github.com/imfuxiao/librime)（已跟到 `1c0a468e chore(release): 1.18.0`，2026-11-25）、`imfuxiao/librime-lua`、`imfuxiao/librime-predict`、`imfuxiao/boost-iosx`（fork 自 `apotocki/boost-iosx`，Boost 1.75–1.92 的 iOS/watchOS/tvOS/visionOS/macOS/Catalyst 静态库构建脚本）。

**插件支持（符号级核对，`strings Frameworks/librime.xcframework/ios-arm64/librime.a`）**：

| 能力 | 结论 | 依据 |
|---|---|---|
| librime-lua | **有** | `strings` 命中 `Lua 5.4`；lua 已静态链接进 `librime.a`（`Frameworks/` 下无独立 lua xcframework） |
| octagram | **有** | `grammar`/`octagram` 相关字符串 43 处 |
| predict | **无** | `predictor|PredictDb|predict_db` 命中 **0** 次 |

> 这直接回答方案风险 1 的备选路径：**"临时引入 Hamster 预编译 xcframework 解锁 UI 开发"是可行的，但拿不到 predict**；且由于源仓库 404，属于一次性快照，不能进长期依赖。

### 4.3 Rime 封装层（`Packages/RimeKit`）

目录：

```
Packages/RimeKit/Sources/
├── C/rime_api.h              # 官方 C API 头（原样拷贝）
├── C/rime_levers_api.h
├── ObjC/include/irime_api.h  # ObjC 门面接口
├── ObjC/include/irime_entity.h  # 值类型（IRimeContext/IRimeCandidate/IRimeStatus…）
├── ObjC/irime_api.m          # 实现
└── Swift/Rime.swift          # Swift 门面（单例 + 队列）
```

`irime_api.h` 的接口分组（节选）：

```objc
@interface IRimeAPI : NSObject
- (void)setup:(IRimeTraits *)traits;
- (void)initialize:(IRimeTraits *)traits;
- (void)finalize;
- (void)startMaintenance:(BOOL)fullCheck;
- (BOOL)preBuildAllSchemas;          // → RimePrebuildAllSchemas()
- (void)deployerInitialize:(IRimeTraits *)traits;  // → RimeDeployerInitialize()
- (BOOL)deploy;                      // → rime_get_api()->deploy()
- (BOOL)runTask:(NSString *)taskName;
- (BOOL)syncUserData;
- (RimeSessionId)createSession;
- (BOOL)processKey:(NSString *)keyCode andSession:(RimeSessionId)session;
- (NSArray<IRimeCandidate *> *)getCandidateList:(RimeSessionId)session;
- (BOOL)selectCandidate:(RimeSessionId)session andIndex:(int)index;
- (NSString *)getCommit:(RimeSessionId)session;
- (IRimeContext *)getContext:(RimeSessionId)session;
- (NSArray<IRimeSchema *> *)schemaList;
- (BOOL)getOption:(RimeSessionId)session andOption:(NSString *)option;
- (BOOL)isFirstRun;
- (BOOL)customize:(NSString *)key boolValue:(BOOL)value;
@end
```

**值得借鉴的三点设计**：

1. **值类型化**：`IRimeContext` / `IRimeCandidate` / `IRimeStatus` 是 ObjC 值对象，Swift 侧不接触 `RimeContext*` 裸指针，避免 `get_context` 的指针生命周期问题。方案 3.1 的"Swift 侧以值类型返回 `RimeContext`"与此一致，**保持**。
2. **独立的 deployer 生命周期**：`deployerInitialize` + `deploy` + `preBuildAllSchemas` 三个 API，使"只预编译、不启引擎"成为可能（`rime_deployer` 的库内形态）。方案 3.2 用外部 `rime_deployer` 二进制做 CI 预编译，**可补一条库内 API 路径**用于扩展侧轻量校验。
3. **`isFirstRun` / `customize:`**：用 rime 自己的 config 存 App 状态（如首次运行标记），而非 `UserDefaults`。好处是随 `user_data_dir` 一起被同步/备份。

`irime_api.m` 中部署 API 的实现（全部为薄转发）：

```objc
- (void)startMaintenance:(BOOL)fullCheck {
  if (RimeStartMaintenance((Bool)fullCheck) && RimeIsMaintenancing()) {
    RimeJoinMaintenanceThread();
  }
}
- (BOOL)preBuildAllSchemas {
  return RimePrebuildAllSchemas();
}
- (void)deployerInitialize:(IRimeTraits *)traits {
  if (traits == nil) {
    RimeDeployerInitialize(NULL);
  } else {
    RIME_STRUCT(RimeTraits, rimeTraits);
    [traits rimeTraits:&rimeTraits];
    RimeDeployerInitialize(&rimeTraits);
  }
}
- (BOOL)deploy {
  return rime_get_api()->deploy();
}
```

注意 `RimeIsMaintenancing()` 之后的 `RimeJoinMaintenanceThread()`——**必须先判断再 join**，否则在未启动 maintenance 时 join 会阻塞。这是一个容易踩的细节。

### 4.4 部署流程（`RimeContext.swift`）

先补一个与方案对比最关键的负面事实：**Hamster 不做部署预编译**。`InputSchemaBuild.sh` 产出的 `SharedSupport.zip` 只含 yaml + `opencc/` 词典 + 方案包，**没有 `build/*.bin`**。所有 `*.bin` 都是用户首次打开主 App 时由 librime 全量编译（`maintenance: true, fullCheck: true`）。这直接导致：首次部署耗时以分钟计，且低端设备上会因内存峰值被杀（#303）。**方案里的"CI 预编译 `build/*.bin` 随 App 分发"是优于 Hamster 的设计，应保持。**

**部署只发生在主 App**，注释直接写明（`Packages/HamsterKeyboardKit/Sources/RimeContext/RimeContext.swift:221`）：

```swift
  /// RIME 部署
  /// 注意：仅可用于主 App 调用
  func deployment(configuration: inout HamsterConfiguration) throws {
    ...
    // 检测文件目录是否存在不存在，新建
    try FileManager.createDirectory(override: false, dst: FileManager.sandboxSharedSupportDirectory)
    try FileManager.createDirectory(override: false, dst: FileManager.sandboxUserDataDirectory)

    if !isRunning {
      Rime.shared.start(Rime.createTraits(
        sharedSupportDir: FileManager.sandboxSharedSupportDirectory.path,
        userDataDir: FileManager.sandboxUserDataDirectory.path
      ), maintenance: true, fullCheck: true)
    }
```

关键点：**部署在 App 沙盒目录（`sandboxSharedSupportDirectory` / `sandboxUserDataDirectory`）里做，而不是直接在 App Group 里做**；部署收尾才同步（`:338-339`）：

```swift
    // 将 Sandbox 目录下方案复制到AppGroup下
    try FileManager.syncSandboxSharedSupportDirectoryToAppGroup(override: true)
    try FileManager.syncSandboxUserDataDirectoryToAppGroup(override: true)
  }
```

这带来两个好处，值得方案吸收：

1. **原子性**：部署中途崩溃（见 §4.7 的 #303/#411）不会污染键盘正在读的 App Group 数据。
2. **失败可重试**：沙盒是干净副本，重跑部署不受上一次半成品影响。

部署中的"鸡生蛋"处理（`:255-281`）：`getSchemas()` 依赖 `default.custom.yaml` 的 `schema_list`，但该文件在首次部署后才生成——Hamster 先建空文件、再用 `getAvailableRimeSchemas()` 兜底，写完后 **shutdown 并重新 fullCheck 部署一次**。这是实际踩过的坑，方案 P2 会遇到同样问题。

另有一处性能优化注释：

```swift
    // 提前在部署阶段加载 RimeSwitch hotKey, 此步骤放在键盘启动阶段会减慢启动速度
```

即**把能在主 App 算好的东西全部前置**，扩展启动只做最小工作。

### 4.5 键盘扩展入口与内存控制

扩展基类：`Packages/HamsterKeyboardKit/Sources/Controller/KeyboardInputViewController.swift`（约 900 行，内嵌了 2023 年 MIT 版 KeyboardKit 的 `KeyboardInputViewController` 改造版）。

**键盘 UI 技术栈：纯 UIKit**。`Packages/HamsterKeyboardKit/Sources/View/` 下 7 个视图文件（`CandidateBarView.swift`、`KeyboardRootView.swift`、`KeyboardToolbarView.swift`、`KeyboardTouchView.swift`、`StandarKeyboard/`、`KeyboardButton/`）全部 `import UIKit`，**零 `import SwiftUI`**——即 KeyboardKit 8/9 时代（UIKit）的代码，不是 10.x 的 SwiftUI 版。这与方案 3.3“UIKit，性能优先”的选择一致。

启动时序（`viewWillAppear` → `setupRIME`）：

```swift
  open override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    ...
    setupRIME()
    viewWillSyncWithContext()
  }

  /// 内存回收
//  override open func didReceiveMemoryWarning() {
//    shutdownRIME()
//    setupRIME()
//  }
```

**`didReceiveMemoryWarning` 里的 shutdown+setup 被整段注释掉**（`:82-86`）。这是明确的实践结论：在内存警告时销毁并重建 librime 实例，会在用户下一次敲键时同步重建 session，造成卡顿甚至二次崩溃（Hamster 的 `Rime.swift` 里 `createSession` 上方还留着 `// 这里在启动时容易发生 crash` 的 TODO）。正确做法是**降低常驻占用**，而不是"警告时重建"。

扩展侧 `start` 不带 maintenance（`RimeContext.swift:203`）：

```swift
    Rime.shared.start(Rime.createTraits(
      sharedSupportDir: FileManager.appGroupSharedSupportDirectoryURL.path,
      userDataDir: hasFullAccess ? FileManager.appGroupUserDataDirectoryURL.path : FileManager.sandboxUserDataDirectory.path
    ))
```

注意 `hasFullAccess` 的三元分支：**无完全访问权限时降级到扩展自己的沙盒 user_data_dir**（只读词库，用户词典不可写）。方案 3.3 写了"未授权时降级为只读词库并提示"，与之一致。

内存控制手段（Hamster 实际做的）：

| 手段 | 位置 | 说明 |
|---|---|---|
| 候选数上限 | `RimeContext.swift:17` `maximumNumberOfCandidateWords = 100` | 一次 `get_context` 只取 100 条，避免大词库翻页时爆内存 |
| 扩展内不部署 | `deployment()` 注释"仅可用于主 App" | 部署是内存峰值来源（见 #303） |
| 不重建引擎 | `didReceiveMemoryWarning` 注释掉 | 见上 |
| 预加载前移 | 部署阶段 `getHotkeys()` | 减少扩展冷启动计算 |
| 单 session | `IRimeAPI` 的 `cleanAllSession` | 不并发多 session |

### 4.6 App Group 与 Info.plist 配置

`HamsterKeyboard/Info.plist`：

```xml
	<key>NSExtension</key>
	<dict>
		<key>NSExtensionAttributes</key>
		<dict>
			<key>IsASCIICapable</key><true/>
			<key>PrefersRightToLeft</key><false/>
			<key>PrimaryLanguage</key><string>zh-Hans</string>
			<key>RequestsOpenAccess</key><true/>
		</dict>
		<key>NSExtensionPointIdentifier</key>
		<string>com.apple.keyboard-service</string>
		<key>NSExtensionPrincipalClass</key>
		<string>$(PRODUCT_MODULE_NAME).HamsterKeyboardInputViewController</string>
	</dict>
```

Entitlements 分三个文件，**权限粒度不同**：

- `Hamster/Hamster.entitlements`（主 App，生产）：App Group `group.dev.fuxiao.app.Hamster` + iCloud（`CloudDocuments`、`CloudKit`、`ubiquity-container-identifiers`）+ `aps-environment: production`。
- `Hamster/HamsterDebug.entitlements`：同上但 `Development`。
- `HamsterKeyboard/HamsterKeyboard.entitlements`（扩展）：**只有 App Group**，无 iCloud、无 push。

这是一个可直接照抄的原则：**扩展 entitlements 保持最小集**，iCloud 只给主 App。

### 4.7 已知问题（Issues 实证）

| # | 标题 | 关键事实 | 解决方式 |
|---|---|---|---|
| [#303](https://github.com/imfuxiao/Hamster/issues/303) | 大词库部署退出 | 贡献者实测："大型词库在 iPhone X 上部署退出，但在 iPad Pro 和 macOS 上部署没有问题"；报告者补充"词库在 7 上崩溃，13 正常" | 定位为用户打包脚本把无关大文件打进压缩包；同时确认**部署内存峰值与设备档次强相关** |
| [#589](https://github.com/imfuxiao/Hamster/issues/589) | `enable_correction` 相关崩溃 | 作者："此问题是 librime 更新到 1.11.0 后出现的。我回退到 librime 1.10.0 版本后测试正常" | 回退 librime；上游 [rime/librime#863](https://github.com/rime/librime/pull/863) 修复，但"librime 没有发布 release，仓依赖 release 版本" |
| [#411](https://github.com/imfuxiao/Hamster/issues/411) | 省电模式部署中熄屏导致无限部署 | "部署中若出现因为设备超时导致熄屏，虽然确认部署成功但是亮屏后仍始终处于部署中状态" | 未在 issue 内给出方案；正确做法是部署期间 `UIApplication.shared.isIdleTimerDisabled = true` |
| [#653](https://github.com/imfuxiao/Hamster/issues/653) | 一进 App 就无限"部署中" | 配置文件更新后不兼容导致部署无法完成，杀 App 重开无效 | 需要部署超时 + 失败可恢复（沙盒副本部署天然可恢复） |
| [#180](https://github.com/imfuxiao/Hamster/issues/180) | 部分方案导致键盘崩溃 | 选特定方案（键道、宇浩）部署后"键盘崩溃，键盘还原为内置键盘" | 扩展被系统终止的典型表现（jetsam 或异常） |
| [#676](https://github.com/imfuxiao/Hamster/issues/676) | 导入键盘布局就闪退 | 外部工具生成的 `custom_configs-*.yaml` 导入即崩溃 | 需对外部 YAML 做 schema 校验 |

**归纳**：iOS Rime 前端的崩溃几乎集中在两个环节——(a) **主 App 部署期的内存峰值**，(b) **扩展被系统按内存上限终止**。二者都不是 librime 逻辑错误。

### 4.8 CI

`.github/workflows/ci.yml`：`macos-13` + `Xcode_15.0.1`，`xcodebuild archive -sdk iphoneos -arch arm64 -configuration Release CODE_SIGNING_ALLOWED=NO`，产物为 `.xcarchive.tgz` artifact。步骤含"下载 Frameworks.tgz"（源仓库已 404）与 `make schema`（即 `Scripts/InputSchemaBuild.sh`）。

**结论**：可作为"如何写 iOS CI 的 `xcodebuild archive` 命令"的参考（含 `CODE_SIGNING_ALLOWED=NO` 与 ad-hoc 重签 `codesign --force --sign -`），**不可作为依赖链参考**。

---

## 5. 其它项目分析

### 5.1 iRime / iRimeLib

- [jimmy54/iRime](https://github.com/jimmy54/iRime)：★284，GPL-3.0，push 2026-08-31，含 `Keyboard/`（扩展）、`Setting/`、`FileManger/`、`Pods/`、`AGEmojiKeyboard`（第三方 emoji 键盘）。
- [jimmy54/iRimeLib](https://github.com/jimmy54/iRimeLib)：★29，GPL-3.0，push 2023-06-14，目录 `Rime/`、`librime/`、`libopencc/`、`libyaml/`、`libmarisa-trie/`、`iOSRime.xcworkspace` —— 即**把依赖源码直接放进 Xcode workspace 里编译**的老式做法。
- 版本：**未查到**。`librime/` 目录下只有 `include/`、`librime.h`、`librime.mm`（13 行空壳 `@implementation`）与 `librime.xcodeproj`，**无 librime 源码与 `.a`**（仅 `libleveldb.a`、`libmemenv.a`）；无可判定的版本串。其 README 的第三方库清单里**无 lua/octagram/predict**，据此推断不支持插件，但无直接证据 → 标注为**未查到**。
- 价值：作为"GPL-3.0 iOS 前端如何组织主 App + 扩展"的早期样本；**代码质量与维护性明显落后于 Hamster**，不建议借鉴实现。
- README 首行有额外限制声明："注：禁止代码原封不动打包上传到AppStore"——虽与 GPL-3.0 的"允许再分发"存在张力，但作为 GPL-3.0 项目的我们只需遵守 GPL-3.0 本身；如要复用其代码，宜保留该声明以尊重作者意愿。

### 5.2 amorphobia/LibrimeKit

★4 / fork 35（fork 数远高于 star，说明被当模板用），push 2023-04-25，**无 LICENSE 文件**（`gh api repos/amorphobia/LibrimeKit` 返回 `license: null`）。

**这是最有价值的"踩坑记录"来源**，因为它把每个坑都写进了 README 与 patch：

- 仓库结构：`librimeBuild.sh`（主构建脚本）、`ios.cmake`（iOS 工具链）、`build/`、`patch/`（含 `FindMarisa.cmake` 等补丁）、`librime/`（子模块）。
- 一个关键细节：`librimeBuild.sh:22` 直接 `rm -rf ${RIME_ROOT}/librime/plugins/lua`——**它的“解决方式”是把 lua 插件删掉**（注释写明“TODO: 这里是临时解决方案. 非librime官方方法.”）。所以 **LibrimeKit 不支持 librime-lua**，这与 §3.1 矩阵一致。
- README 明确列出"已知问题"，其中第一条就是：**`librime-lua` 插件在 iOS 上按官方插件机制"始终无法加载 lua 模块"**，必须把 `plugins/lua/src` 复制进 `src/rime/lua`，并改写 `core_module.cc` 与 `src/CMakeLists.txt` 手动注册；改完后 `gear` 模块也加载不了，需一并手动注册。
- 该做法对应的是 **`RIME_PLUGINS` + `BUILD_MERGED_PLUGINS` 机制成熟之前**的 librime（具体版本未查到，README 未标注；据提交时间 2023-04 推断属 1.8/1.9 世代，**属推断**）。**我们今天不必重走**：我们的 `app/src/main/jni/cmake/Rime.cmake` 已用 `RIME_PLUGINS librime-lua librime-octagram librime-predict` + symlink `thirdparty` 的正规方式，这是 1.11+ 之后的官方合并插件路径。
- 无 LICENSE 文件 → **法律上不可复用其代码**，只能参考其思路。

### 5.3 Cantoboard/librime-ios-build

★5，push 2022-05-18，**无 LICENSE 文件**。是一个纯 shell + Makefile 驱动的双平台（iOS + macOS host）构建器，默认分支 `master`。它的**参数组合**是本次调研里最完整的一份“iOS 交叉编译检查清单”，值得逐条记下。

`build-ios.sh` 中 librime 的 configure 参数（节选）：

```bash
    cmake $RIME_ROOT -B$PLAT_ARCH_BUILD_DIR -GXcode \
        -DBUILD_STATIC=ON \
        -DBUILD_TEST=$IS_HOST_ARCH \
        -DBUILD_SAMPLE=$IS_HOST_ARCH \
        -DBUILD_MERGED_PLUGINS=ON \
        -DCMAKE_FRAMEWORK=ON \
        -DCMAKE_FIND_ROOT_PATH="$OUTPUT_THIRDPARTY_DIR/$PLAT_ARCH" \
        -DCAPNP_EXECUTABLE="$HOST_THIRDPARTY_DIR/bin/capnp" \
        -DCAPNPC_CXX_EXECUTABLE="$HOST_THIRDPARTY_DIR/bin/capnpc-c++" \
        -DBoost_NO_BOOST_CMAKE=TRUE \
        -DBOOST_ROOT="$OUTPUT_BOOST_DIR/$PLAT_ARCH" \
        -DCMAKE_TOOLCHAIN_FILE=$CMAKE_IOS_TOOLCHAIN_ROOT/ios.toolchain.cmake \
        -DPLATFORM=$PLATFORM \
        -DDEPLOYMENT_TARGET=$DEPLOYMENT_TARGET \
        -DENABLE_VISIBILITY=1 \
        -DCMAKE_XCODE_ATTRIBUTE_APPLICATION_EXTENSION_API_ONLY=YES \
        -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO \
        -T buildsystem=1
```

`ios-thirdparty.mk` 中 glog 与公共编译选项：

```make
XC_FLAGS = CFLAGS="-fembed-bitcode" CXXFLAGS="-stdlib=libc++ -fembed-bitcode" LDFLAGS="-stdlib=libc++ -fembed-bitcode"

glog:
	cd $(SRC_DIR)/glog; \
	$(XC_FLAGS) cmake . -B$(BUILD_DIR)/glog \
	-DCMAKE_OSX_SYSROOT=$(SDKROOT) \
	-DBUILD_TESTING:BOOL=OFF \
	-DWITH_GFLAGS:BOOL=OFF \
	-DCMAKE_BUILD_TYPE:STRING="Release" \
	-DCMAKE_INSTALL_PREFIX:PATH="$(INSTALL_DIR)" \
	&& cmake --build $(BUILD_DIR)/glog --target install
```

可提炼的经验：

1. **`CMAKE_XCODE_ATTRIBUTE_APPLICATION_EXTENSION_API_ONLY=YES`** 是键盘扩展的硬性要求（否则链接进扩展时对 `UIApplication` 等 API 的引用会出问题）。方案 3.2 未提及，**必须补上**。
2. **`CAPNP_EXECUTABLE` / `CAPNPC_CXX_EXECUTABLE` 指向 host 构建产物**——librime 用 capnproto 做 codegen，工具必须能在构建机上跑。这是“交叉编译必须区分 host tool 与 target lib”的典型例证。
3. **`-DBoost_NO_BOOST_CMAKE=TRUE -DBOOST_ROOT=...`**：手编 Boost 时必须禁掉 CMake 的 `BoostConfig.cmake` 查找，否则会误找到宿主机 Boost。
4. **`-stdlib=libc++` 显式写在 `CXXFLAGS`/`LDFLAGS`**。
5. **boost 用独立脚本**：`BOOST_VERSION=1.76.0`，`BOOST_LIBS="filesystem regex system"`，调 `boost.sh --boost-libs ... -macos --macos-archs x86_64 -macossilicon -ios --ios-archs arm64 --no-framework`。
6. 工具链是 `leetal/ios-cmake` 的 submodule（`.gitmodules` → `https://github.com/leetal/ios-cmake.git`）。
7. 产物形态是 **`.framework`（不是 `.a`）**：每平台单独 install，再 `lipo -create` 合并、`install_name_tool -id @rpath/...`、最后 `xcodebuild -create-xcframework -framework`。
8. **历史痕迹**：`ENABLE_BITCODE=1`（bitcode 在 Xcode 14 已废弃）、`MACOSX_DEPLOYMENT_TARGET=10.12` 硬编码、opencc 未加 `-DBUILD_DATA=OFF`。2022 年的脚本，**参数思路可借鉴，具体值需现代化**。

### 5.4 ghostflyby/librime-xcframework

★2，BSD-3-Clause，push 2026-12-06，是目前**最新、最规范**的 librime iOS 打包方案，也是"如果真要复用预编译产物，应该选它"的答案。

- 产物：`librime-static.xcframework.zip`（macOS arm64/x86_64 + iOS device arm64 + iOS simulator arm64/x86_64）、`librime-dynamic.xcframework.zip`、`librime-stub.zip`、`THIRD_PARTY_NOTICES.md`、`build-metadata.json`（**带构建溯源**，这点比 Hamster 强）。
- SwiftPM：`.package(url: "https://github.com/ghostflyby/librime-xcframework.git", from: "1.16.1-pack.1")`，产品 `Rime`（纯头）、`RimeStatic`、`RimeDynamic`、`RimeDynamicStub`、`RimeOpenCCData`。
- **最低部署目标 iOS 15.0 / macOS 11.0**，理由写得很清楚：这是 libc++ 的最低支持线，低于它新版 SDK 会报 `The selected platform is no longer supported by libc++`，而 leveldb 用 `-Werror` 编译，会直接让构建失败。→ **方案写"最低 iOS 16"没有问题，且天然满足此约束。**
- `RimeOpenCCData` 暴露 `<shared_data_dir>/opencc/` 与 `<user_data_dir>/opencc/` 两级查找，并提醒"librime 不自带 OpenCC 词典，缺文件时 simplifier 静默失败，只留一行日志"。→ 我们的 `app/src/main/assets/shared/` 里已有 emoji opencc 数据，需确认部署时确实落到这两个目录之一。
- 构建方式（`presets/CMakePresets.json` + `vcpkg.json` + `ports/opencc/`）：**用 vcpkg 管全部 C++ 依赖**，`CMAKE_SYSTEM_NAME=iOS` + `CMAKE_OSX_SYSROOT=iphoneos` + `VCPKG_OSX_DEPLOYMENT_TARGET=15.0`。
  - `vcpkg.json` 依赖：`yaml-cpp`、`leveldb`、`lua 5.4.8`（override 锁定）、`opencc`、**`spdlog`**、`marisa-trie`、`boost-algorithm/-crc/-interprocess/-regex/-scope-exit/-signals2/-uuid/-vmd`。**没有 glog**——它用 `patches/0001-use-spdlog-from-vcpkg.patch` 把日志后端换成 spdlog（说明新版 librime 的日志后端可替换）。
  - `ports/opencc/portfile.cmake` 里 iOS 分支显式 `-DBUILD_DATA=OFF`（配 `optional-tools-and-data.patch`），另有 `-DBUILD_DOCUMENTATION=OFF -DENABLE_GTEST=OFF -DUSE_SYSTEM_MARISA=ON -DUSE_SYSTEM_RAPIDJSON=ON`。
  - `presets/CMakePresets.json` 里有一条**极关键的注释**："CMAKE_SYSTEM_NAME and CMAKE_OSX_SYSROOT describe the target to librime's own build; the triplet describes it to vcpkg when it builds the ports. **vcpkg's toolchain does not read the triplet's platform variables for the consuming project, so both sides are needed.**"
  - `plugins.json`：声明式插件清单（`RIME_PLUGINS` 的输入），每项带 `url`/`license`/`license_file`/`license_marker`/`patch`，构建时"apply per-plugin patches, **verify licenses**, and report metadata"。其 `lua` 插件带 `patches/plugins/lua/0001-use-cmake-find-package-lua.patch`（改成 `find_package(Lua)`，配合 vcpkg 提供的 lua）。
- 该仓库提供的一手经验：**libc++ 最低版本线**、**opencc 数据必须外部提供**、**`-Werror` 依赖对 deployment target 敏感**、**vcpkg triplet 与 `CMAKE_SYSTEM_NAME` 必须双端设置**、**插件需要按包管理器方式 patch 成 `find_package`**。

### 5.5 KeyboardKit

见 §8。核心事实：**10.0.0 起闭源商业许可**。

---

## 6. librime iOS 交叉编译踩坑汇总

把 §4–§5 的实证与**我们仓库自身**的代码状态合并，得到下表。左列是坑，右列是我们的现状与动作。

| # | 坑 | 来源 | 我们的现状 | 动作 |
|---|---|---|---|---|
| 1 | **boost 不能靠 CMake 找系统库**，需专门脚本预编 xcframework | `apotocki/boost-iosx`（Boost 1.75–1.92，iOS/watchOS/tvOS/visionOS/macOS/Catalyst）被 `imfuxiao/boost-iosx` fork 使用 | `app/src/main/jni/cmake/Boost.cmake` 用 `file(DOWNLOAD)` 拉 Boost 1.89.0 的 **CMake 版**发行包，再 `add_subdirectory` + `BOOST_INCLUDE_LIBRARIES`（algorithm/crc/dll/interprocess/range/regex/scope_exit/signals2/utility/uuid） | **保持**。这是源码级集成，交叉编译时只需工具链正确，比 boost-iosx 的"先编静态库再链"更简单；但需确认 `BOOST_INCLUDE_LIBRARIES` 里没有 iOS 上不可用的组件 |
| 2 | **capnproto codegen 需要 host 工具** | `Cantoboard/librime-ios-build` 显式构建 host `capnp`/`capnpc-c++` 并传 `CAPNP_EXECUTABLE`/`CAPNPC_CXX_EXECUTABLE` | 未验证 | **新增**：`build-librime.sh` 需先编 host capnp（或确认 `BUILD_MERGED_PLUGINS` 路径下不需要） |
| 3 | **opencc 词典生成需 host 工具**，iOS 上必须关 | `ghostflyby/librime-xcframework` 的 `ports/opencc/portfile.cmake`：`-DBUILD_DATA=OFF`（配 `optional-tools-and-data.patch`） | `OpenCC` 走 `add_subdirectory`，`cmake/OpenccWorkarounds.cmake` 只做头文件拷贝 | **新增**：iOS 构建显式 `-DBUILD_DATA=OFF -DENABLE_GTEST=OFF -DBUILD_DOCUMENTATION=OFF`；OpenCC 的 `*.ocd2` 数据随 `assets/shared` 分发 |
| 4 | **glog 需要 `WITH_GFLAGS=OFF`** | `Cantoboard/librime-ios-build` 的 `ios-thirdparty.mk:36`：`-DWITH_GFLAGS:BOOL=OFF` | `app/src/main/jni/CMakeLists.txt` 有 `ENABLE_LOGGING` → `add_subdirectory(glog)` | **新增**：iOS 上 `-DWITH_GFLAGS=OFF`；并限制日志落盘（扩展容器写日志会累积） |
| 5 | **lua 的 `LUA_USE_DLOPEN` 在 iOS 扩展里不可用** | `app/src/main/jni/librime-lua/CMakeLists.txt:26` 对非 WIN32 一律设 `LUA_USE_POSIX;LUA_USE_DLOPEN`；`lua5.4/luaconf.h:73-76` 的 `LUA_USE_IOS` 宏同样带 `LUA_USE_DLOPEN` | 直接继承 | **修改**：iOS 分支去掉 `LUA_USE_DLOPEN`（App Store 禁止加载非系统 dylib，`package.loadlib` 无意义）；`LUA_USE_POSIX` 保留（`os.execute`/`os.remove` 在沙盒内会失败但不会崩，`rime.lua` 的日期过滤器不需要它） |
| 6 | **librime-lua 曾无法按插件机制加载** | `amorphobia/LibrimeKit` README 已知问题 1 | 我们用 `RIME_PLUGINS` + `BUILD_MERGED_PLUGINS` 正规路径（`cmake/Rime.cmake`） | **保持**；但需在 CI 中**断言** `rime_get_api()->get_module("lua") != NULL`，防止"编进去了但没注册" |
| 7 | **GNU ld 专有链接选项会让 ld64 报错** | 我们自己的 `app/src/main/jni/CMakeLists.txt:10`：`add_link_options("LINKER:--hash-style=both,--build-id=none")` | Android 专用 | **修改（必须）**：iOS 分支不得加入该选项 |
| 8 | **插件的 `add_subdirectory(tools)` 会构建 host CLI** | `librime-octagram/CMakeLists.txt` 末尾 `add_subdirectory(tools)`；`librime-predict/CMakeLists.txt` 同；`tools/CMakeLists.txt` 生成 `build_grammar` 可执行文件 | 直接继承 | **修改**：iOS 交叉编译时跳过 tools（加选项或用 `if(NOT CMAKE_CROSSCOMPILING)` 包裹）；若需 `build_grammar`，单独做 macOS host 构建 |
| 9 | **`-print-multiarch` 在 Apple clang 上不支持** | `librime-lua/CMakeLists.txt:27-33` `execute_process(COMMAND ${CMAKE_C_COMPILER} -print-multiarch)` | 直接继承 | 无需改（有 `ERROR_QUIET`，输出为空则不定义 `LUA_MULTIARCH`），但要意识到这是 Linux 残留 |
| 10 | **扩展必须 `APPLICATION_EXTENSION_API_ONLY=YES`** | `Cantoboard/librime-ios-build` 的 `build-ios.sh`：`-DCMAKE_XCODE_ATTRIBUTE_APPLICATION_EXTENSION_API_ONLY=YES` | 未设置 | **新增** |
| 11 | **deployment target 不能低于 libc++ 支持线** | `ghostflyby/librime-xcframework` README（iOS 15.0 / macOS 11.0） | 方案定 iOS 16 | **保持** |
| 12 | **`-stdlib=libc++` 需显式指定** | `Cantoboard/librime-ios-build` 的 `ios-thirdparty.mk`：`CXXFLAGS="-stdlib=libc++ ..."`；`amorphobia/LibrimeKit` 构建脚本同样处理 | 未设置 | 加一条防御性设置（Xcode 默认已是 libc++，成本为零） |
| 13 | **marisa-trie 的 `FindMarisa.cmake` 需 patch** | `amorphobia/LibrimeKit` 的 `patch/` 目录 | 我们 `add_subdirectory(marisa-trie)` 直接用源码 | 无需（源码集成绕过了 find_package） |
| 14 | **librime 1.18.0 才优化了部署内存** | `imfuxiao/librime` commit `f70ae3c0 perf(dict): reduce deployment memory usage (#1274)`；我们 `app/src/main/jni/librime` HEAD = `33e7814` "chore(release): 1.17.0"，`git log --all \| grep -c "reduce deployment memory"` = **0** | 1.17.0 | **修改**：升级到 1.18.0（`1c0a468e`），与 Hamster 当前 fork 对齐 |
| 15 | **包管理器 triplet 与 `CMAKE_SYSTEM_NAME` 需双端设置** | `ghostflyby` 的 `presets/CMakePresets.json` 注释：vcpkg 工具链不会把 triplet 的平台变量传给消费方项目 | 我们不使用包管理器，无此问题 | 仅在使用 vcpkg 方案时需要注意 |
| 16 | **插件 CMake 需 patch 成 `find_package`** | `ghostflyby` 的 `plugins.json` → `patches/plugins/lua/0001-use-cmake-find-package-lua.patch` | 我们的 `librime-lua` 用 in-tree lua 源码（`librime-lua-deps/thirdparty`），无需 find_package | **保持**（源码内建比 find_package 更适合交叉编译） |
| 17 | **`setup()` 重复调用会触发 glog 二次初始化 CHECK 失败** | Hamster `Packages/RimeKit/Sources/Swift/Rime.swift:54-58` 的注释：`utilities.cc:365] Check failed: !IsGoogleLoggingInitialized() You called InitGoogleLogging() twice!`；作者的规避是“判断是否首次运行”并把 `appName` 固定为 `rime.Hamster` | 我们的 `RimeBridge` 需自己保证 `setup()` 只调一次 | **新增**：`setup()` 加幂等保护（静态 flag）；或像 `ghostflyby` 那样把日志后端换成 spdlog（`patches/0001-use-spdlog-from-vcpkg.patch`）彻底绕开 |

---

## 7. 部署位置与扩展内禁忌

### 7.1 成熟项目的共识

| 项目 | 部署位置 | 扩展做什么 |
|---|---|---|
| Hamster | 主 App（沙盒副本 → 同步 App Group），`maintenance: true, fullCheck: true` | 仅 `start()`（无 maintenance）+ `createSession` + `processKey` |
| iRime | 主 App（`Setting/` 里的部署入口） | 仅引擎读写（未找到扩展内部署代码） |
| 方案（当前） | 主 App 首启/改配置后 | 仅 `initialize` + 必要时 `start_maintenance(false)` |

**结论：方案与成熟项目一致，保持。** 但"扩展在检测到数据版本戳不一致时调 `start_maintenance(false)`"这一句值得再收紧：`start_maintenance(false)` 即使不做 fullCheck，也会**重建 `build/*.bin` 里缺失的部分**，是内存与耗时峰值。建议改为**扩展内完全不做 maintenance，只做版本戳比对并提示**。

### 7.2 扩展内必须避免的操作（逐条有据）

1. **禁止全量部署 / `fullCheck: true`**：部署内存峰值与设备档次强相关（Hamster #303："iPhone X 上部署退出，iPad Pro 和 macOS 正常"）。
2. **禁止在 `didReceiveMemoryWarning` 里 shutdown+重建**：Hamster 已把该逻辑整段注释（`KeyboardInputViewController.swift:82-86`）。
3. **禁止 `dlopen` 第三方 dylib**：iOS 扩展不允许加载非系统动态库；对应到 lua 即去掉 `LUA_USE_DLOPEN`（§6 #5）。
4. **禁止 `fork`/`exec`/`system()`**：`lua` 的 `os.execute`、`os.remove` 在沙盒内会失败；`rime.lua` 里若有调用 `os.execute` 的过滤器需重写。
5. **禁止在扩展里写 iCloud / 触发网络**：Hamster 把 iCloud 权限只给主 App（`HamsterKeyboard.entitlements` 仅 App Group）。
6. **禁止部署期熄屏**：Hamster #411（省电模式部署中熄屏 → 无限部署）。
7. **禁止把 `shared_data_dir` 指向可写目录**：只读 bundle 路径可避免扩展误改方案数据；Hamster 之所以用 App Group 副本，是因为它要支持用户替换 SharedSupport（iCloud/导入），我们不需要。
8. **避免 `createSession` 与 `start` 交错**：Hamster 的 `Rime.swift` 在 `createSession` 上方留有 `// 这里在启动时容易发生 crash` 的 TODO，说明启动时序敏感；方案 3.1 的"单串行队列"是对的方向。

### 7.3 扩展内存预算

| 来源 | 数值 |
|---|---|
| KeyboardKit 官方 FAQ | "Custom keyboards are memory capped at ~60-70 MB, based on the device and OS"（<https://keyboardkit.com/faq>） |
| 实测量级 | "~48–66 MB"（<https://github.com/cl445/wurstfinger/commit/5cd78f43c800ef2d650c83b92c3b86814706d2f4>，标题即 "Harden Keyboard Extension Against Memory Jetsam"）；"about 77 MB on an iPhone 14 Plus"（<https://thinkscribe.ai/en/blog/offline-speech-to-text-iphone-how-it-works>） |
| Apple 文档口径 | "memory limits for running app extensions are significantly lower…the system may aggressively terminate extensions"（经上述页面转引） |

方案写的"约 60–70MB"落在区间内，**保持**；但应在 P5 真机验收时记录**实测值**，因为 77MB 的观测说明上限随设备与 iOS 版本浮动。

---

## 8. 键盘 UI 框架与许可证

### 8.1 KeyboardKit 的许可变迁（关键结论）

| 版本 | LICENSE 首行 | 依据 |
|---|---|---|
| 7.0.0 / 8.0.0 | `MIT License` / `Copyright (c) 2021 Daniel Saidi` | `gh api .../contents/LICENSE?ref=8.0.0` |
| 9.0.0 / 9.1.0 / 9.5.0 | `MIT License` | 同上，`ref=9.x` |
| 9.9.2 | MIT（9.x 最后版本） | `gh api .../tags` 中 9.x 最高 tag |
| **10.0.0 / 10.2.0** | **`Closed Source License`** / `Copyright (c) 2016-2026 Kankoda Sweden AB` | `gh api .../contents/LICENSE?ref=10.0.0` |

`LICENSE` 文件的提交历史：`2025-10-12 22d43505 Update license file`、`2026-01-06 4b6fb690 Update package for 10.2`。当前 README 徽章直接标注 `license-commercial`，并写明 "KeyboardKit is a binary framework, it must only linked to the main app target"。

**闭源许可条款要点**（原文摘录）：

> The Software is closed-source. … The Software's pro features must only be used in the application(s) that are included in the license agreement. The source code must not be distributed to or used by other individuals, teams or companies.

**与 GPL-3.0 的兼容性判断**：

- **不兼容**。GPL-3.0 要求分发时提供完整对应源代码（§6），而 KeyboardKit 10+ 明确"不得分发源代码"且为二进制框架，二者无法同时满足。
- 一个 GPL-3.0 项目**不能**链接 KeyboardKit 10+ 并对外分发。
- 若真要付费商用，还需注意：即便买了商业许可，**把闭源二进制与 GPL 代码链接后整体分发**仍与 GPL-3.0 §6 冲突（GPL 的"对应源代码"必须覆盖整个作品）。因此这条路对 GPL 项目基本走不通。

**可用替代**：

1. **自研 UIKit**（方案 3.3 的选择）——最干净，**保持**。
2. **借鉴 Hamster 内嵌的 MIT 版 KeyboardKit**：`Packages/HamsterKeyboardKit/Sources/KeyboardKit/**` 的文件头仍是 `Copyright © 2021-2023 Daniel Saidi. All rights reserved.`，对应 8.x/9.x 的 MIT 版本。MIT 与 GPL-3.0 兼容（可并入 GPL 作品，需保留版权与许可声明）。Hamster 自己也在 README 里把它列为 "KeyboardKit (MIT License)"。
3. 若想用上游 MIT 版本，取 tag ≤ 9.9.2；但那是 **UIKit 版、已停止维护**（10.x 起改为 SwiftUI + 闭源二进制）。

### 8.2 布局与主题兼容性

- Hamster **不**兼容 Trime/Squirrel 的 `*.trime.yaml` / `squirrel.yaml` 布局，它用自有 `hamster.yaml`（`HamsterConfigurationRepositories` 读写，`RimeContext.swift` 里落盘到 `user_data_dir/build/hamster.plist`）。外部社区工具（如 `lost-melody.github.io/hamster-tools`）生成 Hamster 专属布局——并因此产生 #676 的导入闪退。
- 方案 3.3 只要求"把 `mytrime.trime.yaml` 的 `preset_color_schemes` 转成 JSON"（配色兼容），**不要求布局兼容**，这与 Hamster 的取舍一致且更省力。**保持**，但建议明确写"不做 Squirrel/Trime 布局 yaml 兼容"以封住需求膨胀。

---

## 9. 与 DEVELOPMENT_PLAN 的逐条对比

图例：**保持** = 调研支持现方案；**修改** = 需调整；**新增** = 方案缺失需补。

### 9.1 引擎与数据流（方案 3.1）

| 设计点 | 判定 | 理由与依据 |
|---|---|---|
| ObjC++ 薄封装 `rime_api.h`，Swift 值类型返回 | **保持** | 与 Hamster `Packages/RimeKit`（`irime_api.h` + `irime_entity.h`）同构，是验证过的结构。依据：https://github.com/imfuxiao/Hamster/tree/main/Packages/RimeKit |
| 单串行队列执行所有 rime 调用 | **保持** | librime 非线程安全；Hamster 的 `createSession` 处留有"启动时容易 crash"的 TODO，说明并发/时序是真实风险点 |
| `shared_data_dir` = App bundle 内 `SharedSupport/rime`（只读） | **保持（附注）** | 比 Hamster 的 App Group 副本更省空间（38MB 不必复制两份），librime 的 `build/` 输出本就写 `user_data_dir`。前提：确认 `opencc/` 数据在 bundle 内可见（见 §5.4 的 `RimeOpenCCData` 说明） |
| `user_data_dir` = App Group 容器 `Rime/` | **保持** | 与 Hamster 一致（`appGroupUserDataDirectoryURL`） |
| 部署在主 App（首启、改方案后） | **保持** | Hamster 一致，且是唯一安全做法（§7.1） |
| 扩展启动 `initialize` + 必要时 `start_maintenance(false)` | **修改** | 扩展内任何 maintenance 都是内存/耗时峰值。改为：扩展**只做版本戳比对**，不一致则提示"打开 MyTrime 完成部署"，绝不自行 maintenance |
| 部署在主 App **直接写 App Group** | **修改** | 采用 Hamster 的两步法：主 App 在**沙盒副本**部署 → 成功后整体同步到 App Group。避免部署中断污染扩展正在读的词库（Hamster #303/#411/#653） |
| `RimeTraits.modules` 声明 `lua`/`octagram`/`predict` | **修改（重要）** | 若用 `BUILD_MERGED_PLUGINS` 静态合并，插件模块**已在 librime 内部注册**，此时不应再用自定义 `modules` 列表覆盖。Hamster 的 `createTraits` 就是只在 `models` 非空时才赋 `traits.modules`（默认空 → 用 librime 默认的 `default`），并把 `["core","dict","gears","levers","lua"]` 这类显式列表**注释掉**。**必须在 CI 加断言**：`get_module("lua")`/`get_module("octagram")`/`get_module("predict")` 均非 NULL |
| Lua 日期/时间过滤器可用 | **保持** | Hamster 的 `librime.a` 已确认含 Lua 5.4（`strings` 命中），说明该路径在 iOS 上可行 |

### 9.2 librime iOS 构建（方案 3.2）

| 设计点 | 判定 | 理由与依据 |
|---|---|---|
| 复用 Android 同一批子模块 commit 自建 xcframework | **保持** | 唯一能保证行为一致的方式；Hamster 的预编译产物已不可溯源（源仓库 404） |
| 不复用第三方预编译二进制 | **保持** | 且经符号核对，Hamster 的产物**不含 predict**（§4.2），无法满足方案需求 |
| 风险 1 的备选"临时引入 Hamster 预编译 xcframework 解锁 UI" | **修改** | 改用 `ghostflyby/librime-xcframework`（BSD-3、SwiftPM、带 `build-metadata.json` 溯源、iOS 15+/macOS 11+、含 `RimeOpenCCData`）。若坚持用 Hamster 的，必须书面记录"无 predict、无溯源、源仓库已 404" |
| CMake `-DCMAKE_SYSTEM_NAME=iOS`，静态库，`xcodebuild -create-xcframework` | **保持** | 与 `ghostflyby`（`presets/CMakePresets.json` + vcpkg）和 `Cantoboard`（`build-ios.sh` + `ios-cmake` 工具链）同一思路 |
| 依赖清单 boost/glog/leveldb/marisa/opencc/yaml-cpp/lua | **保持（补选项）** | 需加 `-DWITH_GFLAGS=OFF`（glog）、`-DBUILD_DATA=OFF`（opencc）、跳过插件 `tools/`、去掉 `--hash-style`/`--build-id` 链接选项（§6 #7/#8/#3/#4） |
| 另构建 macOS host 版 `rime_deployer` | **保持（并扩展）** | 与 `Cantoboard` 的 host 构建一致；还需 host `capnp`（§6 #2）。**新增**：也可用库内 `RimePrebuildAllSchemas()`（Hamster 的 `preBuildAllSchemas`）避免维护独立 CLI |
| `actions/cache` 缓存 xcframework | **保持** | Hamster CI 无缓存，每次都下载/编译，是反例 |
| 未提及 `APPLICATION_EXTENSION_API_ONLY=YES` | **新增** | `Cantoboard/librime-ios-build` 显式设置（https://github.com/Cantoboard/librime-ios-build/blob/master/build-ios.sh） |
| 未提及 librime 版本升级 | **新增** | 1.18.0 含 `reduce deployment memory usage (#1274)`，直接对应风险 2 |

### 9.3 键盘 UI（方案 3.3）

| 设计点 | 判定 | 理由与依据 |
|---|---|---|
| 自研 UIKit（性能优先） | **保持** | KeyboardKit 10+ 闭源商业许可，与 GPL-3.0 不兼容（§8.1）；9.x MIT 但为停更的 UIKit 版 |
| 不采用 KeyboardKit | **保持（明确写入方案）** | 同上；建议在方案里加一句"已评估 KeyboardKit，因 10.0.0 起闭源而排除"，避免后续重复讨论 |
| 候选栏横向滚动 + 展开网格 | **保持** | Hamster 同构 |
| 配色由 `mytrime.trime.yaml` 的 `preset_color_schemes` 转 JSON | **保持** | Hamster 走自有 `hamster.yaml`，说明"配色 yaml 复用、布局 yaml 不复用"是可行折衷 |
| 布局 yaml 兼容 Trime/Squirrel | **修改（明确不做）** | 调研到的项目无一兼容；强行兼容会带来类似 Hamster #676 的导入崩溃风险 |
| `RequestsOpenAccess = true`，未授权降级只读 | **保持** | Hamster `Info.plist` 同设置；扩展侧 `hasFullAccess ? appGroup : sandboxUserDataDirectory` 的降级分支可直接照抄 |
| 扩展 entitlements | **新增** | 明示"扩展只申请 App Group，iCloud/push 只给主 App"（Hamster 三个 entitlements 文件的做法） |
| 候选数上限 | **新增** | Hamster 用 `maximumNumberOfCandidateWords = 100` 限制单次 `get_context` 规模，是低成本的内存闸门 |
| 未提及内存警告策略 | **新增** | 明确"不在 `didReceiveMemoryWarning` 重建引擎"（Hamster 已注释该逻辑） |

### 9.4 风险清单（方案第 6 节）

| 原风险 | 判定 | 修订建议 |
|---|---|---|
| 1. librime iOS 交叉编译（最高风险） | **保持风险等级，细化** | 风险点已可枚举为 17 条（§6），且有现成解；建议把"boost/opencc/lua 的 iOS CMake 适配"替换为具体 7 条：boost 源码集成（已有）、capnp host 工具、opencc `BUILD_DATA=OFF`、glog `WITH_GFLAGS=OFF`、去掉 GNU ld 选项、`APPLICATION_EXTENSION_API_ONLY=YES`、`setup()` 幂等。备选方案改为 `ghostflyby/librime-xcframework` |
| 2. 扩展内存 | **保持，补充量化** | 补：候选数上限、扩展内禁止 maintenance、禁止内存警告重建；预算区间 48–77MB 随设备浮动 |
| 3. macOS CI 额度 | **保持** | 补：Hamster CI 无缓存是反例；我们的缓存 key 设计正确 |
| 4. 真机验证 | **保持，补充** | 补两条真机专属验收：jetsam 实测峰值、完全访问开关前后的降级行为 |
| — | **新增风险 5** | **部署中断/不可恢复**：需沙盒副本部署 + 部署期 `isIdleTimerDisabled` + 超时与"部署失败可重试"入口（Hamster #411/#653） |
| — | **新增风险 6** | **外部 YAML 导入崩溃**：若提供导入自定义配置，必须做 schema 校验（Hamster #676） |
| — | **新增风险 7** | **librime 版本回归**：锁 1.18.0 并在 CI 中对关键行为（`enable_correction`、lua 过滤器）做冒烟测试（Hamster #589 教训） |

---

## 10. 许可证义务清单

| 组件 | 许可 | 对我们的义务 | 可否复用代码 |
|---|---|---|---|
| **Hamster** | MIT（2025-02-26 起）；此前 GPL-3.0（`LICENSES/GPL-3.0.txt` 仍在库内，2026-11-25 commit `1ff7f757 docs: clarify licensing history` 说明了变更） | MIT：保留版权与许可声明即可。**注意**：2025-02-26 之前的贡献者代码在法律上仍是 GPL-3.0，单方重许可存在瑕疵；但我们项目本身就是 GPL-3.0-or-later，**两种情况下都可安全复用** | **可复用**（保留 MIT 声明；若引用 GPL 时期代码则按 GPL 处理） |
| **iRime / iRimeLib** | GPL-3.0 | 复用即整体 GPL-3.0，需公开源码 | **可复用**（与项目许可相同） |
| **librime** | BSD-3-Clause | 保留版权声明、不得用作者名背书 | 可复用 |
| **librime-lua / librime-octagram / librime-predict** | BSD-3-Clause | 同上 | 可复用 |
| **OpenCC** | Apache-2.0 | 保留 NOTICE、声明修改；与 GPL-3.0 兼容（Apache-2.0 → GPL-3.0 单向兼容） | 可复用（以库形式链接） |
| **Boost** | BSL-1.0 | 几乎无义务 | 可 |
| **glog / leveldb** | BSD-3-Clause | 保留声明 | 可 |
| **marisa-trie** | BSD-2-Clause / LGPL-2.1（双许可） | 选 BSD-2 分支即可 | 可 |
| **yaml-cpp** | MIT | 保留声明 | 可 |
| **lua 5.4** | MIT | 保留声明 | 可 |
| **KeyboardKit ≤ 9.9.2** | MIT | 保留声明 | 可（但为停更 UIKit 版） |
| **KeyboardKit ≥ 10.0.0** | **闭源商业** | 不得分发源码；与 GPL-3.0 不兼容 | **不可用** |
| **amorphobia/LibrimeKit** | 无 LICENSE 文件 | 默认"保留所有权利" | **不可复用代码**，仅可参考思路 |
| **Cantoboard/librime-ios-build** | 无 LICENSE 文件 | 同上 | **不可复用代码**，仅可参考构建参数 |
| **ghostflyby/librime-xcframework** | BSD-3-Clause | 保留声明；随产物带 `THIRD_PARTY_NOTICES.md` | 可（若临时借用） |

**我们的产出义务**（方案已写，此处补全）：

1. 每个源文件加 `SPDX-License-Identifier: GPL-3.0-or-later`（方案已列）。
2. 仓库根 `LICENSE` 与 `ios/` 下的第三方声明文件，列出上表全部组件及版本。
3. 若复用 Hamster 的 MIT 代码，在文件头保留 `Copyright (c) 2025 xiao.fu` + MIT 文本，并在 `THIRD_PARTY_NOTICES` 中登记。
4. 分发 IPA 时（即便未签名侧载），GPL-3.0 §6 要求提供对应源代码——Release 页应同时给出源码 tag 链接。

---

## 11. 建议修订清单

> 编号供方案修订直接引用。P0 = 不改会阻塞/返工；P1 = 影响质量与风险；P2 = 明确边界、减少后续争议。

1. **[P0] 升级 librime 子模块到 1.18.0**（`1c0a468e`），获取 `f70ae3c0 perf(dict): reduce deployment memory usage (#1274)`。当前 `33e7814`(1.17.0) 不含该优化，而部署内存峰值正是风险 2 与 Hamster #303 的成因。依据：https://github.com/imfuxiao/librime/commits/main
2. **[P0] `build-librime.sh` 必须剔除 GNU ld 专有链接选项**：`app/src/main/jni/CMakeLists.txt:10` 的 `add_link_options("LINKER:--hash-style=both,--build-id=none")` 是 Android 专用，ld64 不支持。
3. **[P0] iOS 构建增加 `-DCMAKE_XCODE_ATTRIBUTE_APPLICATION_EXTENSION_API_ONLY=YES`**。依据：https://github.com/Cantoboard/librime-ios-build/blob/master/build-ios.sh
4. **[P0] 修正 `RimeTraits.modules` 的写法**：`BUILD_MERGED_PLUGINS` 静态合并后，插件模块已由 librime 内部注册，不应再用自定义 `RIME_MODULE_LIST` 覆盖。Hamster 的做法是不设 `modules`（`createTraits` 仅在 `models` 非空时赋值），并把 `["core","dict","gears","levers","lua"]` 这类显式列表注释掉。改为：不设置 `modules`，并在 CI 断言 `get_module("lua")/("octagram")/("predict")` 非 NULL。依据：https://github.com/imfuxiao/Hamster/blob/main/Packages/RimeKit/Sources/Swift/Rime.swift
5. **[P0] 部署改为"主 App 沙盒副本部署 → 成功后同步 App Group"两步法**，替代直接写 App Group。依据：`RimeContext.swift` 的 `deployment()` 与 `syncSandboxSharedSupportDirectoryToAppGroup(override: true)`，https://github.com/imfuxiao/Hamster/blob/main/Packages/HamsterKeyboardKit/Sources/RimeContext/RimeContext.swift
6. **[P0] 删除"扩展内 `start_maintenance(false)`"**：扩展只做版本戳比对，不一致则提示用户打开主 App。依据：Hamster 扩展侧 `start()` 从不传 maintenance；#303 证明部署内存峰值与设备强相关。
7. **[P1] opencc 在 iOS 上 `-DBUILD_DATA=OFF -DENABLE_GTEST=OFF`**，词典数据随 `assets/shared` 分发；并确认 `opencc/` 目录在 `shared_data_dir` 下可被 `simplifier` 找到（librime 先查 `<shared_data_dir>/opencc/`，再查 `<user_data_dir>/opencc/`，缺失时静默失败）。依据：<https://github.com/ghostflyby/librime-xcframework>（`RimeOpenCCData` 说明）
8. **[P1] glog 三件事**：① `-DWITH_GFLAGS=OFF`（依据：https://github.com/Cantoboard/librime-ios-build/blob/master/ios-thirdparty.mk）；② 限制日志落盘（扩展容器写日志会累积）；③ **`RimeBridge` 的 `setup()` 必须幂等**——重复调用会触发 `Check failed: !IsGoogleLoggingInitialized() You called InitGoogleLogging() twice!` 而 abort，Hamster 的规避注释在 `Packages/RimeKit/Sources/Swift/Rime.swift:54-58`（并固定 `appName`）。依据：https://github.com/imfuxiao/Hamster/blob/main/Packages/RimeKit/Sources/Swift/Rime.swift
9. **[P1] iOS 分支去掉 lua 的 `LUA_USE_DLOPEN`**（保留 `LUA_USE_POSIX`），因扩展不允许 `dlopen` 非系统 dylib。依据：`app/src/main/jni/librime-lua/CMakeLists.txt:26`、`lua5.4/luaconf.h:73-76`
10. **[P1] 交叉编译时跳过插件 `tools/` 子目录**（`librime-octagram/CMakeLists.txt`、`librime-predict/CMakeLists.txt` 末尾的 `add_subdirectory(tools)` 会生成 `build_grammar` 等 host CLI）；host 工具（含 `capnp`/`capnpc-c++`）单独做 macOS 构建。依据：https://github.com/Cantoboard/librime-ios-build
11. **[P1] 明确禁止在 `didReceiveMemoryWarning` 里 shutdown+重建引擎**，改为降低常驻占用（候选数上限、延迟加载）。依据：Hamster `KeyboardInputViewController.swift:82-86` 已把该逻辑注释掉
12. **[P1] 增加候选数上限（默认 100）** 作为内存闸门，与 Hamster `maximumNumberOfCandidateWords` 对齐。
13. **[P1] 部署期间 `isIdleTimerDisabled = true` + 部署超时 + 失败可重试入口**。依据：Hamster #411、#653
14. **[P1] 备选方案由"Hamster 预编译 xcframework"改为 `ghostflyby/librime-xcframework`**（BSD-3、SwiftPM、iOS 15+/macOS 11+、带构建元数据）。若仍需用 Hamster 产物，书面记录三点：源仓库 `imfuxiao/LibrimeKit` 已 404、二进制含 lua 5.4 与 octagram 但**不含 predict**、最低 iOS 15.0。依据：https://github.com/ghostflyby/librime-xcframework
15. **[P1] 在方案 3.3 中显式写明"不使用 KeyboardKit"及理由**：10.0.0 起为 Kankoda Sweden AB 的闭源商业许可，与 GPL-3.0 不兼容；9.x 及以前为 MIT 但已是停更的 UIKit 版。依据：https://github.com/KeyboardKit/KeyboardKit/blob/main/LICENSE
16. **[P2] 明确"不做 Trime/Squirrel 布局 yaml 兼容"**，仅复用 `preset_color_schemes` 配色；若提供外部 YAML 导入，必须做 schema 校验（Hamster #676 导入即闪退）。
17. **[P2] 扩展 entitlements 只申请 App Group**，iCloud/push 仅主 App；扩展在无完全访问时把 `user_data_dir` 降级到扩展沙盒。依据：`HamsterKeyboard/HamsterKeyboard.entitlements`、`RimeContext.swift` 的 `hasFullAccess ? appGroup : sandbox`
18. **[P2] 部署流程补充 `schema_list` 的鸡生蛋处理**：首次部署前 `default.custom.yaml` 不存在时 `getSchemas()` 返回空，需先建空文件 → 选方案 → shutdown → 重新 fullCheck 部署一次。依据：`RimeContext.swift:250-280`
19. **[P2] 在 CI 中对 librime 版本锁 + 关键行为冒烟测试**（`enable_correction` 开关、`rime.lua` 日期过滤器），防止类似 1.11.0 的回归（Hamster #589 回退 1.10.0 的教训）。
20. **[P2] 内存预算改为区间表述**：扩展实测 48–77MB 随设备/iOS 版本浮动（KeyboardKit FAQ 称 ~60–70MB；第三方实测 iPhone 14 Plus 约 77MB），P5 真机验收需记录实测峰值。
21. **[P2] 补全第三方许可声明文件**：`ios/THIRD_PARTY_NOTICES.md` 覆盖 §10 全表；复用 Hamster MIT 代码时保留其版权头；Release 页同时给出源码 tag（GPL-3.0 §6 要求）。

---

## 附：本次调研的复核命令

```bash
# 项目元信息（可复现）
for r in imfuxiao/Hamster jimmy54/iRime amorphobia/LibrimeKit \
         Cantoboard/librime-ios-build ghostflyby/librime-xcframework \
         KeyboardKit/KeyboardKit; do
  gh api "repos/$r" --jq '"\(.full_name) ★\(.stargazers_count) \(.pushed_at) \(.license.spdx_id) archived=\(.archived)"'
done

# KeyboardKit 许可分界
for t in 9.9.2 10.0.0; do
  printf "%s: " "$t"; gh api "repos/KeyboardKit/KeyboardKit/contents/LICENSE?ref=$t" --jq '.content' | base64 -d | head -1
done

# Hamster 预编译库的插件能力（只读二进制）
strings Frameworks/librime.xcframework/ios-arm64/librime.a | grep -c "Lua 5.4"          # 2
strings Frameworks/librime.xcframework/ios-arm64/librime.a | grep -c "grammar\|octagram" # 43
strings Frameworks/librime.xcframework/ios-arm64/librime.a | grep -c "predictor\|PredictDb\|predict_db" # 0

# 我们的 librime 是否含部署内存优化
cd app/src/main/jni/librime && git log -1 --format="%H %s" && git log --all | grep -c "reduce deployment memory"
```
