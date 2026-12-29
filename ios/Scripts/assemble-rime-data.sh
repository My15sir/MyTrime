#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# 组装 iOS 专用的 Rime 共享数据集（RimeShared）。
#
# 用法：assemble-rime-data.sh <目标目录>
#
# 规则（project.yml 的构建脚本与 CI 的 RimeBridge 集成测试都调用本脚本，
# 白名单只维护这一份）：
#   1. 从 app/src/main/assets/shared 按白名单复制（不再整目录复制）；
#   2. 再用 ios/RimeData/ 下的同名文件/目录覆盖（iOS 专用精简配置）；
#   3. 若 ios/build/rime-prebuilt/ 存在（CI 预编译产物），复制为 <DST>/build/；
#      MYTRIME_REQUIRE_PREBUILT=1 时缺失即失败（Release 构建强制要求）；
#      存在时移除拼音源词库（运行时只读 .bin），不存在时下载雾凇词库源文件；
#   4. 打印最终文件清单；若出现 PY_c 开头的文件则失败。
#
# 白名单刻意不含 PY_c.* 与 mytrime.trime.yaml（后者只在构建期给
# gen-color-schemes.py / gen-symbol-panels.py 生成 JSON 用，不进 bundle）。

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${IOS_DIR}/.." && pwd)"
SHARED_SRC="${REPO_ROOT}/app/src/main/assets/shared"
OVERRIDE_SRC="${IOS_DIR}/RimeData"

if [ "$#" -ne 1 ] || [ -z "${1:-}" ]; then
  echo "用法: $0 <目标目录>" >&2
  exit 2
fi
DST="$1"

if [ ! -d "${SHARED_SRC}" ]; then
  echo "error: 共享数据目录不存在：${SHARED_SRC}" >&2
  exit 1
fi
if [ ! -d "${OVERRIDE_SRC}" ]; then
  echo "error: iOS 覆盖目录不存在：${OVERRIDE_SRC}" >&2
  exit 1
fi

WHITELIST_FILES=(
  double_pinyin_flypy.schema.yaml
  pinyin_simp.dict.yaml
  tigress.schema.yaml
  tigress.dict.yaml
  tigress_ci.dict.yaml
  tigress_simp_ci.dict.yaml
  tigress.extended.dict.yaml
  symbols.yaml
  rime.lua
)
WHITELIST_DIRS=(
  opencc
)

mkdir -p "${DST}"
# 清空目标目录：避免旧的 PY_c.* 或其他残留混进 RimeShared。
find "${DST}" -mindepth 1 -maxdepth 1 -exec rm -rf {} +

for name in "${WHITELIST_FILES[@]}"; do
  if [ ! -f "${SHARED_SRC}/${name}" ]; then
    echo "error: 白名单文件不存在：${SHARED_SRC}/${name}" >&2
    exit 1
  fi
  cp "${SHARED_SRC}/${name}" "${DST}/${name}"
done

for name in "${WHITELIST_DIRS[@]}"; do
  if [ ! -d "${SHARED_SRC}/${name}" ]; then
    echo "error: 白名单目录不存在：${SHARED_SRC}/${name}" >&2
    exit 1
  fi
  cp -R "${SHARED_SRC}/${name}" "${DST}/${name}"
done

# iOS 专用覆盖：同名文件/目录整体替换。
shopt -s nullglob
for entry in "${OVERRIDE_SRC}"/*; do
  base="$(basename "${entry}")"
  rm -rf "${DST:?}/${base}"
  cp -R "${entry}" "${DST}/${base}"
done
shopt -u nullglob

# P8：构建期预编译的词库（CI 产出）随 IPA 放进 RimeShared/build/。
PREBUILT_SRC="${IOS_DIR}/build/rime-prebuilt"
if [ -d "${PREBUILT_SRC}" ]; then
  rm -rf "${DST}/build"
  cp -R "${PREBUILT_SRC}" "${DST}/build"
  # 运行时只读 build/*.bin，拼音源词库不进 App，减小安装体积。
  rm -f "${DST}/pinyin_simp.dict.yaml" "${DST}/mytrime_pinyin.dict.yaml"
  for required in default.yaml double_pinyin_flypy.schema.yaml tigress.schema.yaml \
    mytrime_pinyin.table.bin mytrime_pinyin.reverse.bin; do
    if [ ! -f "${DST}/build/${required}" ]; then
      echo "error: 预编译词库缺少 build/${required}：${PREBUILT_SRC}" >&2
      exit 1
    fi
  done
elif [ "${MYTRIME_REQUIRE_PREBUILT:-0}" = "1" ]; then
  echo "error: 缺少预编译词库：${PREBUILT_SRC}（MYTRIME_REQUIRE_PREBUILT=1）" >&2
  exit 1
else
  # 没有预编译产物时需要源词库供 librime 部署。
  bash "${SCRIPT_DIR}/fetch-rime-ice.sh"
  cp -R "${IOS_DIR}/build/rime-ice/cn_dicts" "${DST}/cn_dicts"
fi

for required in default.yaml double_pinyin_flypy.schema.yaml tigress.schema.yaml; do
  if [ ! -f "${DST}/${required}" ]; then
    echo "error: 组装后的 RimeShared 缺少 ${required}" >&2
    exit 1
  fi
done

if find "${DST}" -iname '*PY_c*' | grep -q .; then
  echo "error: RimeShared 里不应出现 PY_c 相关文件：" >&2
  find "${DST}" -iname '*PY_c*' >&2
  exit 1
fi

echo "RimeShared: $(du -sh "${DST}" | cut -f1) ($(find "${DST}" -type f | wc -l | tr -d ' ') 个文件)"
echo "RimeShared 文件清单（${DST}）："
(cd "${DST}" && find . -type f | LC_ALL=C sort)
