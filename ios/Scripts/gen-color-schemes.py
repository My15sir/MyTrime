#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
"""把共享数据里的 Trime 配色方案转成 iOS 用的 JSON。

数据源（唯一一份，不复制进 ios/）：
    app/src/main/assets/shared/mytrime.trime.yaml
        preset_color_schemes: 46 套方案（颜色是 ARGB 十进制整数）
        fallback_colors:      缺字段时的同方案内映射

输出：
    ios/MyTrimeKeyboard/Resources/color_schemes.json
        * 只搬运 MyTrimeCore 的 KeyboardColorScheme 真正用到的字段
          （其余 AAA/BBB/szbdb 之类的键属于 Trime 布局内部变量，iOS 不用）；
        * 字段名保持 yaml 原样（snake_case），解析期的补齐规则见
          ColorSchemeStore（fallback_colors → default 方案同名值 → 硬编码兜底）；
        * 方案按 id 排序、字段按名字排序、缩进 2、结尾换行：重复运行结果逐字节一致，
          CI 会重新生成并 `git diff --exit-code` 校验。

用法（PyYAML 装在系统 dist-packages 时可用 -I，隔离环境变量与用户 site）：
    python3 -I ios/Scripts/gen-color-schemes.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

try:
    import yaml
except ImportError:  # pragma: no cover - 仅用于给出可执行的提示
    sys.stderr.write(
        "error: 缺少 PyYAML。Debian/Ubuntu: sudo apt-get install -y python3-yaml；"
        "macOS: python3 -m pip install --user pyyaml\n"
    )
    raise SystemExit(1)

# 仓库根目录（本脚本在 ios/Scripts/ 下）。
REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_YAML = REPO_ROOT / "app/src/main/assets/shared/mytrime.trime.yaml"
DEFAULT_OUTPUT = REPO_ROOT / "ios/MyTrimeKeyboard/Resources/color_schemes.json"

# 与 MyTrimeCore/Sources/MyTrimeCore/Theme/ColorScheme.swift 的
# ColorSchemeField 一一对应；改动需两边同步（有单测抽查）。
COLOR_FIELDS = (
    "back_color",
    "candidate_text_color",
    "comment_text_color",
    "hilited_candidate_text_color",
    "hilited_candidate_back_color",
    "text_color",
    "keyboard_back_color",
    "key_back_color",
    "key_text_color",
    "hilited_key_back_color",
    "off_key_back_color",
    "off_key_text_color",
    "on_key_back_color",
    "on_key_text_color",
    "key_symbol_color",
)

KEY_COLOR_REF_FIELDS = (
    "key_back_color",
    "key_text_color",
    "key_symbol_color",
    "hilited_key_back_color",
    "hilited_key_text_color",
)

LAYOUT_KEYBOARDS = ("default", "number")

SCHEMA_VERSION = 1


def referenced_custom_color_names(data: dict) -> set[str]:
    """提取 default / number 布局按键实际引用的自定义色名。"""
    keyboards = data.get("preset_keyboards")
    if not isinstance(keyboards, dict):
        return set()
    standard_fields = set(COLOR_FIELDS)
    refs: set[str] = set()
    for kb_name in LAYOUT_KEYBOARDS:
        kb = keyboards.get(kb_name)
        if not isinstance(kb, dict):
            continue
        keys = kb.get("keys")
        if not isinstance(keys, list):
            continue
        for entry in keys:
            if not isinstance(entry, dict):
                continue
            if entry.get("click") in (None, ""):
                continue
            for field in KEY_COLOR_REF_FIELDS:
                val = entry.get(field)
                if isinstance(val, str) and val and val not in standard_fields:
                    refs.add(val)
    return refs


def load_yaml(path: Path) -> dict:
    if not path.is_file():
        raise SystemExit(f"error: 找不到 {path}")
    with path.open("rb") as handle:
        # mytrime.trime.yaml 里用了 YAML 锚点/别名（&hgap / *hgap），
        # safe_load 支持；不用 FullLoader 以免执行任意构造。
        data = yaml.safe_load(handle)
    if not isinstance(data, dict):
        raise SystemExit(f"error: {path} 顶层不是映射")
    return data


def build_document(data: dict) -> dict:
    schemes = data.get("preset_color_schemes")
    if not isinstance(schemes, dict) or not schemes:
        raise SystemExit("error: mytrime.trime.yaml 缺少 preset_color_schemes")
    fallback = data.get("fallback_colors") or {}
    if not isinstance(fallback, dict):
        raise SystemExit("error: fallback_colors 不是映射")

    custom_refs = sorted(referenced_custom_color_names(data))

    entries = []
    for scheme_id in sorted(schemes):
        raw = schemes[scheme_id]
        if not isinstance(raw, dict):
            raise SystemExit(f"error: 方案 {scheme_id} 不是映射")
        colors = {}
        for field in COLOR_FIELDS:
            value = raw.get(field)
            if value is None:
                continue
            if not isinstance(value, int) or isinstance(value, bool):
                raise SystemExit(
                    f"error: 方案 {scheme_id} 的 {field} 不是整数：{value!r}"
                )
            if not 0 <= value <= 0xFFFFFFFF:
                raise SystemExit(
                    f"error: 方案 {scheme_id} 的 {field} 超出 ARGB 范围：{value}"
                )
            colors[field] = value
        if not colors:
            raise SystemExit(f"error: 方案 {scheme_id} 一个颜色字段都没有")

        custom_colors = {}
        for ref in custom_refs:
            value = raw.get(ref)
            if value is None:
                continue
            if not isinstance(value, int) or isinstance(value, bool):
                raise SystemExit(
                    f"error: 方案 {scheme_id} 的自定义色 {ref} 不是整数：{value!r}"
                )
            if not 0 <= value <= 0xFFFFFFFF:
                raise SystemExit(
                    f"error: 方案 {scheme_id} 的自定义色 {ref} 超出 ARGB 范围：{value}"
                )
            custom_colors[ref] = value

        entry = {"id": scheme_id, "name": str(raw.get("name") or scheme_id)}
        # 深/浅配对（数据里只有 steam.light_scheme = default）。
        for key, target in (("dark_scheme", "darkScheme"), ("light_scheme", "lightScheme")):
            paired = raw.get(key)
            if isinstance(paired, str) and paired:
                entry[target] = paired
        entry["colors"] = {field: colors[field] for field in sorted(colors)}
        entry["custom_colors"] = {ref: custom_colors[ref] for ref in sorted(custom_colors)}
        entries.append(entry)

    if not any(entry["id"] == "default" for entry in entries):
        raise SystemExit("error: 缺少 default 方案（解析期要用它做兜底）")

    return {
        "schemaVersion": SCHEMA_VERSION,
        "generatedFrom": "app/src/main/assets/shared/mytrime.trime.yaml",
        "generator": "ios/Scripts/gen-color-schemes.py",
        "fallbackColors": {key: str(fallback[key]) for key in sorted(fallback)},
        "schemes": entries,
    }


def main(argv: list[str]) -> int:
    yaml_path = Path(argv[1]) if len(argv) > 1 else DEFAULT_YAML
    output_path = Path(argv[2]) if len(argv) > 2 else DEFAULT_OUTPUT

    document = build_document(load_yaml(yaml_path))
    text = json.dumps(document, indent=2, ensure_ascii=False, sort_keys=False) + "\n"

    output_path.parent.mkdir(parents=True, exist_ok=True)
    # newline="\n"：避免在别的平台上写出 CRLF，保证 CI 的 diff 校验稳定。
    with output_path.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)

    print(
        f"已生成 {output_path}（{len(document['schemes'])} 套方案，"
        f"{len(text.encode('utf-8'))} 字节）"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
