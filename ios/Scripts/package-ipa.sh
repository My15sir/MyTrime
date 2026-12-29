#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# 构建 Release 真机包（arm64）并封装为未签名 IPA，供 AltStore / SideStore /
# Sideloadly 等工具侧载。
#
# 前提：
#   - macOS + Xcode（xcodebuild / xcodegen / lipo / otool / PlistBuddy）
#   - 已准备 ios/Vendor/CRime.xcframework（见 ios/Scripts/build-librime.sh）
#
# 产物：
#   ios/build/ipa/MyTrime-<version>-unsigned.ipa
#   ios/build/ipa/MyTrime-<version>-unsigned.ipa.sha256
#
# 脚本末尾会从 IPA 实际解包读回并逐项校验关键文件、架构、平台版本、扩展
# Info.plist；任何一项不满足即失败。

set -euo pipefail

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
XCCONFIG_PATH="${IOS_DIR}/Config/Base.xcconfig"
XCFRAMEWORK="${IOS_DIR}/Vendor/CRime.xcframework"
BUILD_DIR="${IOS_DIR}/build"
DERIVED_DATA="${BUILD_DIR}"
ARTIFACT_DIR="${BUILD_DIR}/ipa"
STAGING_DIR="${ARTIFACT_DIR}/staging"
VERIFY_DIR="${ARTIFACT_DIR}/verify"

for tool in xcodegen xcodebuild lipo otool unzip zip ditto shasum; do
  command -v "${tool}" >/dev/null 2>&1 || die "找不到必需工具：${tool}（需要 macOS + Xcode）"
done
[ -d "${XCFRAMEWORK}" ] || die "缺少 ${XCFRAMEWORK}，请先运行 ios/Scripts/build-librime.sh"
[ -f "${XCCONFIG_PATH}" ] || die "缺少 ${XCCONFIG_PATH}"

VERSION="$(sed -n 's/^[[:space:]]*MARKETING_VERSION[[:space:]]*=[[:space:]]*//p' "${XCCONFIG_PATH}" \
  | tail -n 1 | tr -d '[:space:]\r')"
[ -n "${VERSION}" ] || die "无法从 ${XCCONFIG_PATH} 读取 MARKETING_VERSION"

IPA_NAME="MyTrime-${VERSION}-unsigned.ipa"
IPA_PATH="${ARTIFACT_DIR}/${IPA_NAME}"
SHA_PATH="${IPA_PATH}.sha256"

log "生成 Xcode 工程（xcodegen generate）"
(cd "${IOS_DIR}" && xcodegen generate)

log "构建 Release iphoneos（Version ${VERSION}，无签名）"
(
  cd "${IOS_DIR}"
  xcodebuild \
    -project MyTrime.xcodeproj \
    -scheme MyTrime \
    -configuration Release \
    -sdk iphoneos \
    -destination 'generic/platform=iOS' \
    -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    build
)

BUILT_APP="${DERIVED_DATA}/Build/Products/Release-iphoneos/MyTrime.app"
[ -d "${BUILT_APP}" ] || die "构建产物不存在：${BUILT_APP}"

# ad-hoc 签名并嵌入 entitlements（“未签名” IPA 的标准做法）：
# AltStore/SideStore 重签名时读取二进制内嵌的 entitlements 决定要注册哪些
# App Group；TrollStore 也要求 entitlements 预先嵌入。CODE_SIGNING_ALLOWED=NO
# 构建出的二进制不含 entitlements，侧载后 App Group 不会被注册，键盘读不到词库。
# 先签内层扩展，再签外层 App（外层签名覆盖内层的哈希）。
log "ad-hoc 签名并嵌入 entitlements"
command -v codesign >/dev/null 2>&1 || die "找不到必需工具：codesign"
APP_ENTITLEMENTS="${IOS_DIR}/MyTrime/MyTrime.entitlements"
APPEX_ENTITLEMENTS="${IOS_DIR}/MyTrimeKeyboard/MyTrimeKeyboard.entitlements"
[ -f "${APP_ENTITLEMENTS}" ] || die "缺少 ${APP_ENTITLEMENTS}"
[ -f "${APPEX_ENTITLEMENTS}" ] || die "缺少 ${APPEX_ENTITLEMENTS}"
codesign --force --sign - --timestamp=none \
  --entitlements "${APPEX_ENTITLEMENTS}" \
  "${BUILT_APP}/PlugIns/MyTrimeKeyboard.appex"
codesign --force --sign - --timestamp=none \
  --entitlements "${APP_ENTITLEMENTS}" \
  "${BUILT_APP}"

log "组装 Payload 并压缩 IPA"
mkdir -p "${ARTIFACT_DIR}"
rm -rf "${STAGING_DIR}" "${VERIFY_DIR}"
rm -f "${IPA_PATH}" "${SHA_PATH}"
mkdir -p "${STAGING_DIR}/Payload"
ditto "${BUILT_APP}" "${STAGING_DIR}/Payload/MyTrime.app"
(cd "${STAGING_DIR}" && zip -qry "${IPA_PATH}" Payload)

[ -f "${IPA_PATH}" ] || die "IPA 生成失败：${IPA_PATH}"

log "从 IPA 读回校验"
mkdir -p "${VERIFY_DIR}"
unzip -q "${IPA_PATH}" -d "${VERIFY_DIR}"

IPA_LIST="$(unzip -Z1 "${IPA_PATH}")"
require_in_ipa() {
  local entry="$1"
  if ! grep -Fxq "${entry}" <<<"${IPA_LIST}"; then
    printf 'ERROR: IPA 内缺少 %s\n' "${entry}" >&2
    exit 1
  fi
  printf '    OK  %s\n' "${entry}"
}

APP_REL="Payload/MyTrime.app"
APPEX_REL="${APP_REL}/PlugIns/MyTrimeKeyboard.appex"
require_in_ipa "${APP_REL}/MyTrime"
require_in_ipa "${APPEX_REL}/MyTrimeKeyboard"
require_in_ipa "${APP_REL}/RimeShared/default.yaml"
require_in_ipa "${APP_REL}/RimeShared/double_pinyin_flypy.schema.yaml"
require_in_ipa "${APP_REL}/RimeShared/build/mytrime_pinyin.table.bin"
require_in_ipa "${APP_REL}/RimeShared/tigress.schema.yaml"
# P8：构建期预编译产物必须随 IPA 打进 RimeShared/build/。
require_in_ipa "${APP_REL}/RimeShared/build/default.yaml"
require_in_ipa "${APP_REL}/RimeShared/build/double_pinyin_flypy.schema.yaml"
require_in_ipa "${APP_REL}/RimeShared/build/tigress.schema.yaml"
if ! grep -Eq "^${APP_REL}/RimeShared/build/.*\.prism\.bin$" <<<"${IPA_LIST}"; then
  printf 'ERROR: IPA 内缺少 %s/RimeShared/build/*.prism.bin\n' "${APP_REL}" >&2
  exit 1
fi
printf '    OK  %s/RimeShared/build/*.prism.bin\n' "${APP_REL}"
# P6：iOS 精简数据集不包含 PY_c（也不允许任何名字带 PY_c 的文件混进 IPA）。
if grep -i 'PY_c' <<<"${IPA_LIST}" >/dev/null; then
  printf 'ERROR: IPA 内出现 PY_c 相关文件：\n' >&2
  grep -i 'PY_c' <<<"${IPA_LIST}" >&2
  exit 1
fi
for rel in "${APP_REL}" "${APPEX_REL}"; do
  require_in_ipa "${rel}/color_schemes.json"
  require_in_ipa "${rel}/symbol_panels.json"
  require_in_ipa "${rel}/keyboard_layouts.json"
done

APP="${VERIFY_DIR}/${APP_REL}"
APPEX="${VERIFY_DIR}/${APPEX_REL}"
MAIN_BIN="${APP}/MyTrime"
APPEX_BIN="${APPEX}/MyTrimeKeyboard"
for binary in "${MAIN_BIN}" "${APPEX_BIN}"; do
  [ -f "${binary}" ] || die "解包后缺少可执行文件：${binary}"
  [ -x "${binary}" ] || die "解包后可执行文件无执行权限：${binary}"
done

# 架构：lipO 读出的 archs 必须恰好为 arm64（真机）。
for binary in "${MAIN_BIN}" "${APPEX_BIN}"; do
  archs="$(lipo -archs "${binary}" | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//')"
  printf '    %-48s archs: %s\n' "$(basename "${binary}")" "${archs}"
  [ "${archs}" = "arm64" ] || die "$(basename "${binary}") 架构应为 arm64，实际：${archs}"
done

# 平台与最低版本：otool -l 的 LC_BUILD_VERSION，platform 2 = iOS，minos 16.0。
for binary in "${MAIN_BIN}" "${APPEX_BIN}"; do
  build_info="$(otool -l "${binary}" | awk '
    /cmd LC_BUILD_VERSION/ { in_build = 1; next }
    in_build && $1 == "platform" { platform = $2 }
    in_build && $1 == "minos" { minos = $2 }
    in_build && $1 == "sdk" && platform != "" && minos != "" { exit }
    END { print platform " " minos }
  ')"
  platform="${build_info%% *}"
  minos="${build_info##* }"
  printf '    %-48s LC_BUILD_VERSION: platform=%s minos=%s\n' \
    "$(basename "${binary}")" "${platform}" "${minos}"
  [ "${platform}" = "2" ] || die "$(basename "${binary}") 的 LC_BUILD_VERSION platform 应为 2（iOS），实际：${platform:-<缺失>}"
  [ "${minos}" = "16.0" ] || die "$(basename "${binary}") 的 LC_BUILD_VERSION minos 应为 16.0，实际：${minos:-<缺失>}"
done

# 扩展 Info.plist：主类存在、RequestsOpenAccess=true。
EXT_INFO="${APPEX}/Info.plist"
[ -f "${EXT_INFO}" ] || die "扩展缺少 Info.plist：${EXT_INFO}"
PRINCIPAL_CLASS="$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPrincipalClass' "${EXT_INFO}")" \
  || die "扩展 Info.plist 缺少 NSExtensionPrincipalClass"
REQUEST_OPEN_ACCESS="$(/usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionAttributes:RequestsOpenAccess' "${EXT_INFO}")" \
  || die "扩展 Info.plist 缺少 RequestsOpenAccess"
printf '    NSExtensionPrincipalClass: %s\n' "${PRINCIPAL_CLASS}"
printf '    RequestsOpenAccess: %s\n' "${REQUEST_OPEN_ACCESS}"
[ -n "${PRINCIPAL_CLASS}" ] || die "NSExtensionPrincipalClass 为空"
case "${REQUEST_OPEN_ACCESS}" in
  true|TRUE|1) ;;
  *) die "RequestsOpenAccess 应为 true，实际：${REQUEST_OPEN_ACCESS}" ;;
esac

log "校验嵌入的 entitlements"
for binary in "${APPEX_BIN}" "${MAIN_BIN}"; do
  entitlements="$(codesign -d --entitlements - --xml "${binary}" 2>/dev/null || codesign -d --entitlements :- "${binary}" 2>/dev/null || true)"
  if ! grep -q "group.com.my15sir.mytrime" <<<"${entitlements}"; then
    die "$(basename "${binary}") 未嵌入 App Group entitlements（侧载后键盘将读不到词库）"
  fi
  printf '    OK  %-44s 含 com.apple.security.application-groups\n' "$(basename "${binary}")"
done
codesign --verify --deep --strict "${APP}" || die "ad-hoc 签名校验失败：${APP}"
printf '    OK  codesign --verify --deep --strict\n'

log "计算 SHA-256"
SHA256="$(shasum -a 256 "${IPA_PATH}" | awk '{print $1}')"
printf '%s  %s\n' "${SHA256}" "${IPA_NAME}" > "${SHA_PATH}"

log "体积"
du -sh "${IPA_PATH}" "${APP}" "${APPEX}" "${APP}/RimeShared"

log "完成"
echo "IPA: ${IPA_PATH}"
echo "SHA-256: ${SHA256}"
echo "SHA 文件: ${SHA_PATH}"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  {
    echo "ipa_path=${IPA_PATH}"
    echo "sha_path=${SHA_PATH}"
    echo "ipa_name=${IPA_NAME}"
    echo "sha256=${SHA256}"
  } >> "${GITHUB_OUTPUT}"
fi
