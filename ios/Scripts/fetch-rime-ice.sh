#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# 下载雾凇拼音（iDvel/rime-ice，GPL-3.0）中文词库的固定版本并校验 SHA-256。
#
# 用法：fetch-rime-ice.sh
# 输出：ios/build/rime-ice/cn_dicts/*.dict.yaml（已存在且校验通过则不重复下载）
#
# 更新词库：改 COMMIT 与下方校验和，并重跑 RimeBridge 测试。

set -euo pipefail

COMMIT="1b6b7d8f02889df9a7fb17e6597bcb4b3835c8f9"
SUMS="1f9a42b91dea6982baee2551981780271aeffd78876662b9c9f324e56b37b120  8105.dict.yaml
1de30492140ebe050d221f29af612f8ec3c1e8045487c8777c89c131c8e715cb  base.dict.yaml
028f95be1ebfbbcb7984d5bd8db593e47b754623a35371172e46e36f2d12da27  ext.dict.yaml
c7475d773e619f61b88d47fa8ec789aba02aa0d1c98edaed309e53487b048b32  others.dict.yaml"

IOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="${IOS_DIR}/build/rime-ice/cn_dicts"
mkdir -p "${OUT}"

verify() { (cd "${OUT}" && printf '%s\n' "${SUMS}" | shasum -a 256 -c - >/dev/null 2>&1); }

if ! verify; then
  while read -r _ name; do
    curl -fsSL --retry 5 --retry-delay 3 -o "${OUT}/${name}" \
      "https://raw.githubusercontent.com/iDvel/rime-ice/${COMMIT}/cn_dicts/${name}"
  done <<<"${SUMS}"
  if ! verify; then
    echo "error: 雾凇词库校验失败：${OUT}" >&2
    exit 1
  fi
fi
echo "雾凇词库就绪：${COMMIT}"
