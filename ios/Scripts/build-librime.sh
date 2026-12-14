#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# 交叉编译 librime 1.18.0（含 lua / octagram / predict 插件）为 CRime.xcframework。
#
# 用法（必须在 macOS + Xcode 上运行）：
#   ios/Scripts/build-librime.sh              # 构建 iphoneos/arm64 + iphonesimulator/arm64+x86_64
#   JOBS=4 ios/Scripts/build-librime.sh       # 限制并行度
#   CLEAN=1 ios/Scripts/build-librime.sh      # 先清空 ios/rime/build
#
# 产物：
#   ios/Vendor/CRime.xcframework
#
# 注意：只显式构建 rime-static 与 rime-ios-modules 两个目标。OpenCC 的 data/ 目录
# 注册了 ALL 目标 Dictionaries（构建期要运行交叉编译出来的 opencc_dict），
# 因此绝不能构建默认的 all 目标。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${IOS_DIR}/.." && pwd)"

RIME_SRC_DIR="${IOS_DIR}/rime"
THIRD_PARTY_DIR="${IOS_DIR}/third_party"
BUILD_ROOT="${IOS_DIR}/rime/build"
ARTIFACT_DIR="${BUILD_ROOT}/artifacts"
HEADER_DIR="${ARTIFACT_DIR}/headers"
VENDOR_DIR="${IOS_DIR}/Vendor"
XCFRAMEWORK="${VENDOR_DIR}/CRime.xcframework"

DEPLOYMENT_TARGET="${DEPLOYMENT_TARGET:-16.0}"
JOBS="${JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || echo 4)}"

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# 注意：不能写成 `nm ... | grep -q`。在 set -o pipefail 下 grep -q 命中即退出，
# nm 随后写管道收到 SIGPIPE（退出码 141），整条管道判为失败——符号越是存在越会
# 被误报为缺失。这里先把 nm 输出落盘，再对文件 grep。
NM_CACHE=""

require_symbol_c() {
  local lib="$1" sym="$2"
  if ! grep -Eq "^[0-9a-fA-F]+ T _${sym}\$" "${NM_CACHE}"; then
    printf 'ERROR: %s 缺少 C 符号 %s\n' "$(basename "${lib}")" "${sym}" >&2
    return 1
  fi
}

require_symbol_cxx() {
  local lib="$1" sym="$2"
  # 必须是已定义符号（T/t/W），避免把 rime_ios_modules.cc 里的未定义引用（U）
  # 误判为插件已链入。
  if ! grep -Eq "^[0-9a-fA-F]+ [TtWw] .*${sym}" "${NM_CACHE}"; then
    printf 'ERROR: %s 缺少符号 %s（C++ 链接，按子串匹配）\n' "$(basename "${lib}")" "${sym}" >&2
    return 1
  fi
}

check_symbols() {
  local lib="$1"
  local failed=0
  NM_CACHE="${lib}.nm.txt"
  nm -g "${lib}" > "${NM_CACHE}" 2>/dev/null || die "nm 读取失败：${lib}"
  printf '    nm 导出符号行数：%s\n' "$(wc -l < "${NM_CACHE}" | tr -d ' ')"
  # extern "C" 导出的入口（Mach-O 符号带下划线前缀）
  require_symbol_c "${lib}" rime_get_api || failed=1
  require_symbol_c "${lib}" mytrime_rime_require_modules || failed=1
  # 插件模块注册函数由 RIME_REGISTER_MODULE 宏在 .cc 里展开，是 C++ 链接，
  # 符号被 mangle（如 __Z22rime_require_module_luav），按子串匹配。
  require_symbol_cxx "${lib}" rime_require_module_lua || failed=1
  require_symbol_cxx "${lib}" rime_require_module_octagram || failed=1
  require_symbol_cxx "${lib}" rime_require_module_predict || failed=1
  if [ "${failed}" -ne 0 ]; then
    die "符号校验失败：$(basename "${lib}")"
  fi
}

ensure_tools() {
  command -v xcrun >/dev/null 2>&1 || die "需要 macOS + Xcode（找不到 xcrun）"
  command -v xcodebuild >/dev/null 2>&1 || die "需要 Xcode（找不到 xcodebuild）"
  if ! command -v ninja >/dev/null 2>&1; then
    log "安装 ninja"
    command -v brew >/dev/null 2>&1 || die "未安装 ninja 且找不到 Homebrew"
    brew install ninja
  fi
  if ! command -v cmake >/dev/null 2>&1; then
    log "安装 cmake"
    command -v brew >/dev/null 2>&1 || die "未安装 cmake 且找不到 Homebrew"
    brew install cmake
  fi
}

check_sources() {
  local missing=0
  for dir in \
    "${THIRD_PARTY_DIR}/librime/CMakeLists.txt" \
    "${THIRD_PARTY_DIR}/librime/deps/spdlog/CMakeLists.txt" \
    "${THIRD_PARTY_DIR}/librime-lua/CMakeLists.txt" \
    "${THIRD_PARTY_DIR}/librime-octagram/CMakeLists.txt" \
    "${THIRD_PARTY_DIR}/librime-predict/CMakeLists.txt" \
    "${REPO_ROOT}/app/src/main/jni/librime-lua-deps/lua5.4/lua.h" \
    "${REPO_ROOT}/app/src/main/jni/snappy/CMakeLists.txt"; do
    if [ ! -e "${dir}" ]; then
      printf 'ERROR: 缺少 %s\n' "${dir}" >&2
      missing=1
    fi
  done
  if [ "${missing}" -ne 0 ]; then
    die "子模块不完整：git submodule update --init --checkout --depth 1 ios/third_party/librime-lua ios/third_party/librime-octagram ios/third_party/librime-predict app/src/main/jni/librime-lua-deps app/src/main/jni/snappy && git -C ios/third_party/librime submodule update --init --recursive --depth 1"
  fi
}

build_slice() {
  local slice="$1" sdk="$2" archs="$3"
  local build_dir="${BUILD_ROOT}/${slice}"
  local sdk_path
  sdk_path="$(xcrun --sdk "${sdk}" --show-sdk-path)"

  log "配置 ${slice}（sdk=${sdk}, archs=${archs}, deployment=${DEPLOYMENT_TARGET}）"
  cmake --version | head -1
  # CMake 4.x 移除了对 cmake_minimum_required(VERSION < 3.5) 的兼容，
  # snappy 等依赖仍声明旧版本；用 CMAKE_POLICY_VERSION_MINIMUM 统一放行，不改子模块。
  cmake -G Ninja \
    -S "${RIME_SRC_DIR}" \
    -B "${build_dir}" \
    -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_SYSROOT="${sdk_path}" \
    -DCMAKE_OSX_ARCHITECTURES="${archs}" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="${DEPLOYMENT_TARGET}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5

  log "构建 ${slice}（-j${JOBS}）"
  cmake --build "${build_dir}" --parallel "${JOBS}" \
    --target rime-static rime-ios-modules
}

merge_slice() {
  local slice="$1"
  local build_dir="${BUILD_ROOT}/${slice}"
  local out="${ARTIFACT_DIR}/libmytrime-rime-${slice}.a"
  local archives=()
  local archive

  while IFS= read -r archive; do
    archives+=("${archive}")
  done < <(find "${build_dir}" -name '*.a' -type f | sort)

  [ "${#archives[@]}" -gt 0 ] || die "${slice}: 构建目录下没有任何 .a"

  log "合并 ${slice} 的 ${#archives[@]} 个静态库"
  for archive in "${archives[@]}"; do
    printf '    %s\n' "${archive#${build_dir}/}"
  done

  rm -f "${out}"
  if [ -x /usr/bin/libtool ]; then
    /usr/bin/libtool -static -o "${out}" "${archives[@]}"
  else
    libtool -static -o "${out}" "${archives[@]}"
  fi

  log "${slice} 架构信息"
  lipo -info "${out}"

  log "${slice} 符号校验"
  check_symbols "${out}"
  printf '    OK: rime_get_api / mytrime_rime_require_modules / lua / octagram / predict\n'
}

prepare_headers() {
  local header
  rm -rf "${HEADER_DIR}"
  mkdir -p "${HEADER_DIR}"

  # librime 的 install 规则同样只装 src/*.h（1.18.0 实际为这 4 个）
  for header in rime_api.h rime_api_deprecated.h rime_api_stdbool.h rime_levers_api.h; do
    [ -f "${THIRD_PARTY_DIR}/librime/src/${header}" ] ||
      die "缺少头文件 ios/third_party/librime/src/${header}"
    cp "${THIRD_PARTY_DIR}/librime/src/${header}" "${HEADER_DIR}/${header}"
  done

  cp "${RIME_SRC_DIR}/mytrime_rime_modules.h" "${HEADER_DIR}/"
  cp "${RIME_SRC_DIR}/module.modulemap" "${HEADER_DIR}/"

  log "导出头文件"
  ls -1 "${HEADER_DIR}"
}

create_xcframework() {
  local device_lib="${ARTIFACT_DIR}/libmytrime-rime-device.a"
  local simulator_lib="${ARTIFACT_DIR}/libmytrime-rime-simulator.a"

  [ -f "${device_lib}" ] || die "缺少 ${device_lib}"
  [ -f "${simulator_lib}" ] || die "缺少 ${simulator_lib}"

  log "生成 CRime.xcframework"
  rm -rf "${XCFRAMEWORK}"
  mkdir -p "${VENDOR_DIR}"
  xcodebuild -create-xcframework \
    -library "${device_lib}" -headers "${HEADER_DIR}" \
    -library "${simulator_lib}" -headers "${HEADER_DIR}" \
    -output "${XCFRAMEWORK}"

  log "CRime.xcframework Info.plist"
  plutil -p "${XCFRAMEWORK}/Info.plist"
  log "CRime.xcframework 内容"
  find "${XCFRAMEWORK}" -maxdepth 2 | sort
  du -sh "${XCFRAMEWORK}"
}

main() {
  log "librime iOS 构建开始（JOBS=${JOBS}）"
  ensure_tools
  check_sources

  if [ "${CLEAN:-0}" = "1" ]; then
    log "清理 ${BUILD_ROOT}"
    rm -rf "${BUILD_ROOT}"
  fi
  mkdir -p "${ARTIFACT_DIR}"

  build_slice device iphoneos arm64
  build_slice simulator iphonesimulator "arm64;x86_64"

  merge_slice device
  merge_slice simulator

  prepare_headers
  create_xcframework

  log "完成：${XCFRAMEWORK}"
}

main "$@"
