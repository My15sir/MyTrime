#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# 在构建期用 librime 预编译 iOS 词库（P8）。
#
# 用法：prebuild-rime-data.sh <simulator-udid>
#
# 背景：免费 Apple ID 侧载拿不到 App Group，主 App 部署出的词库键盘永远读不到；
# 改为在 CI 用 librime 编译好 build/，随 IPA 放进 RimeShared/build/，
# 主 App 与键盘都不再部署，直接加载预编译产物。
#
# 步骤（每一步失败都退出非零）：
#   1. 组装精简数据集到 ios/build/rime-shared-src（不含 build/）；
#   2. 单独起进程跑 PrebuildTests/testExportPrebuiltData：
#      以 rime-shared-src 为 shared、临时目录为 user 部署，导出
#      <user>/build/（除 user.yaml）到 ios/build/rime-prebuilt；
#   3. 组装 ios/build/rime-verify（源 + build/），再单独起进程跑
#      PrebuildTests/testPrebuiltRuntime 验证预编译产物可直接加载。
#
# 注意：librime 的 setup 在同一进程内只生效一次，两个测试必须各自单独
# 起 xcodebuild 进程（-only-testing）。

set -euo pipefail

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

if [ "$#" -ne 1 ] || [ -z "${1:-}" ]; then
  echo "用法: $0 <simulator-udid>" >&2
  exit 2
fi
UDID="$1"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
RIME_BRIDGE_DIR="${IOS_DIR}/Packages/RimeBridge"
DERIVED_DATA="${IOS_DIR}/build/rime-prebuild-derived"
SHARED_SRC_DIR="${IOS_DIR}/build/rime-shared-src"
PREBUILT_OUT="${IOS_DIR}/build/rime-prebuilt"
VERIFY_DIR="${IOS_DIR}/build/rime-verify"

for tool in xcodebuild xcrun; do
  command -v "${tool}" >/dev/null 2>&1 || die "找不到必需工具：${tool}（需要 macOS + Xcode）"
done
[ -d "${IOS_DIR}/Vendor/CRime.xcframework" ] \
  || die "缺少 ${IOS_DIR}/Vendor/CRime.xcframework，请先运行 ios/Scripts/build-librime.sh"
[ -d "${RIME_BRIDGE_DIR}" ] || die "缺少 ${RIME_BRIDGE_DIR}"

log "1/3 组装精简 Rime 数据集（不含 build/）：${SHARED_SRC_DIR}"
rm -rf "${SHARED_SRC_DIR}"
bash "${SCRIPT_DIR}/assemble-rime-data.sh" "${SHARED_SRC_DIR}"
# assemble-rime-data.sh 在 ios/build/rime-prebuilt 存在时会复制 build/，
# 这里明确移除，保证导出用例从干净的源数据部署。
rm -rf "${SHARED_SRC_DIR}/build"

log "2/3 运行 testExportPrebuiltData 生成预编译词库：${PREBUILT_OUT}"
rm -rf "${PREBUILT_OUT}"
rm -rf "${DERIVED_DATA}/Logs/Test"
(
  cd "${RIME_BRIDGE_DIR}"
  TEST_RUNNER_RIME_SHARED_DIR="${SHARED_SRC_DIR}" \
  TEST_RUNNER_MYTRIME_PREBUILT_OUT="${PREBUILT_OUT}" \
  xcodebuild test \
    -scheme RimeBridge \
    -destination "platform=iOS Simulator,id=${UDID}" \
    -derivedDataPath "${DERIVED_DATA}" \
    -only-testing:RimeBridgeTests/PrebuildTests/testExportPrebuiltData \
    -parallel-testing-enabled NO \
    CODE_SIGNING_ALLOWED=NO
)

[ -d "${PREBUILT_OUT}" ] || die "预编译词库输出目录不存在：${PREBUILT_OUT}"

log "3/3 组装校验数据集（源 + build/）并运行 testPrebuiltRuntime：${VERIFY_DIR}"
rm -rf "${VERIFY_DIR}"
MYTRIME_REQUIRE_PREBUILT=1 bash "${SCRIPT_DIR}/assemble-rime-data.sh" "${VERIFY_DIR}"
[ -f "${VERIFY_DIR}/build/default.yaml" ] \
  || die "校验数据集缺少 build/default.yaml：${VERIFY_DIR}"

rm -rf "${DERIVED_DATA}/Logs/Test"
(
  cd "${RIME_BRIDGE_DIR}"
  TEST_RUNNER_MYTRIME_PREBUILT_VERIFY_SHARED="${VERIFY_DIR}" \
  xcodebuild test \
    -scheme RimeBridge \
    -destination "platform=iOS Simulator,id=${UDID}" \
    -derivedDataPath "${DERIVED_DATA}" \
    -only-testing:RimeBridgeTests/PrebuildTests/testPrebuiltRuntime \
    -parallel-testing-enabled NO \
    CODE_SIGNING_ALLOWED=NO
)

log "预编译词库完成"
echo "预编译词库: ${PREBUILT_OUT} ($(find "${PREBUILT_OUT}" -type f | wc -l | tr -d ' ') 个文件)"
echo "校验数据集: ${VERIFY_DIR}"
