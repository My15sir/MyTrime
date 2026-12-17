#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
"""把共享数据里的 `liquid_keyboard` 转成 iOS 符号/表情面板 JSON。

数据源（唯一一份，不复制进 ios/）：
    app/src/main/assets/shared/mytrime.trime.yaml
        liquid_keyboard.keyboards: 面板 id 的顺序
        liquid_keyboard.<id>:      每个面板的 name / type / keys

输出：
    ios/MyTrimeKeyboard/Resources/symbol_panels.json
        * 面板字段：id / name / type / items[{label, text}]；
        * SINGLE：keys 为字符串时按字素簇拆分（emoji 组合序列、变体选择符、
          肤色修饰符、ZWJ 序列与国旗区域指示符都不拆开）；keys 为列表时逐项处理
          （字符串或 {click, label}，label 缺省用 click；click 为空的换行占位跳过并提示）；
        * HISTORY：输出空 items，由运行时记录最近 30 个常用符号；
        * SYMBOL（symbollist）：{标签: /code} 映射，text 为送给 rime 的 /code；
        * VAR_LENGTH：按列表处理，输出类型保留 VAR_LENGTH，UI 单元格按文字自适应；
        * TABS：面板容器本身，跳过；
        * 未识别的类型打印警告并跳过，不静默丢数据；
        * 每个生成面板打印条目数；输出确定性（固定字段顺序、2 空格缩进、结尾换行），
          CI 会重新生成并 `git diff --exit-code` 校验。

用法：
    python3 -I ios/Scripts/gen-symbol-panels.py [yaml] [output]
"""

from __future__ import annotations

import json
import sys
import unicodedata
from pathlib import Path

try:
    import yaml
except ImportError:  # pragma: no cover - 仅用于给出可执行的提示
    sys.stderr.write(
        "error: 缺少 PyYAML。Debian/Ubuntu: sudo apt-get install -y python3-yaml；"
        "macOS: python3 -m pip install --user pyyaml\n"
    )
    raise SystemExit(1)

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_YAML = REPO_ROOT / "app/src/main/assets/shared/mytrime.trime.yaml"
DEFAULT_OUTPUT = REPO_ROOT / "ios/MyTrimeKeyboard/Resources/symbol_panels.json"

SCHEMA_VERSION = 1
KNOWN_TYPES = {"SINGLE", "HISTORY", "SYMBOL", "TABS", "VAR_LENGTH"}


def _is_regional_indicator(cp: int) -> bool:
    return 0x1F1E6 <= cp <= 0x1F1FF


def _is_extend(ch: str) -> bool:
    cp = ord(ch)
    # Mn/Me 覆盖组合附加符号与变体选择符；Mc 是 spacing combining mark，
    # 在字素簇里同样附着在前一个基字符上。
    if unicodedata.category(ch) in ("Mn", "Me", "Mc"):
        return True
    # Variation Selectors（VS1-16、VS17-256）、ZWJ/ZWNJ、肤色修饰符、
    # emoji tag 序列（旗帜等）以及 keycap 组合附加符。
    return (
        0xFE00 <= cp <= 0xFE0F
        or 0xE0100 <= cp <= 0xE01EF
        or cp in (0x200C, 0x200D, 0x20E3)
        or 0x1F3FB <= cp <= 0x1F3FF
        or 0xE0020 <= cp <= 0xE007F
    )


def split_graphemes(text: str) -> list[str]:
    """保守的扩展字素簇拆分（不依赖第三方 regex 模块）。

    覆盖本项目需要的组合序列：肤色修饰符、变体选择符、keycap、ZWJ 序列、
    组合附加符与国旗（成对区域指示符）。不追求完整的 UAX #29（如韩文字母
    组合、Indic 音标），但不会把 emoji 组合序列拆散。
    """
    clusters: list[str] = []
    for ch in text:
        if not clusters:
            clusters.append(ch)
            continue
        prev_cluster = clusters[-1]
        prev_ch = prev_cluster[-1]
        prev_cp = ord(prev_ch)
        cp = ord(ch)

        # ZWJ 与其后的字符都留在同一簇；以 ZWJ 结尾的簇继续吸收下一个字符。
        if prev_cp == 0x200D or ch == "\u200d":
            clusters[-1] += ch
            continue
        # 国旗：两个区域指示符组成一个簇。
        if (
            _is_regional_indicator(cp)
            and _is_regional_indicator(prev_cp)
            and len(prev_cluster) == 1
        ):
            clusters[-1] += ch
            continue
        if _is_extend(ch):
            clusters[-1] += ch
            continue
        clusters.append(ch)
    return clusters


def _self_test_graphemes() -> None:
    # 这些样例直接保护本脚本最容易被拆坏的两类：肤色修饰符与变体选择符。
    assert split_graphemes("👋🏻❤️") == ["👋🏻", "❤️"]
    assert split_graphemes("👨‍👩‍👧‍👦") == ["👨‍👩‍👧‍👦"]
    assert split_graphemes("1️⃣🇨🇳") == ["1️⃣", "🇨🇳"]
    assert split_graphemes("e\u0301a") == ["e\u0301", "a"]


def _string_items(text: str) -> list[dict[str, str]]:
    return [
        {"label": cluster, "text": cluster}
        for cluster in split_graphemes(text)
        if cluster != ""
    ]


def _list_items(keys: list, panel_id: str) -> tuple[list[dict[str, str]], int]:
    items: list[dict[str, str]] = []
    skipped = 0
    for index, entry in enumerate(keys):
        if isinstance(entry, str):
            if entry == "":
                skipped += 1
                sys.stderr.write(f"warning: {panel_id} 第 {index} 项为空字符串，已跳过\n")
                continue
            items.append({"label": entry, "text": entry})
        elif isinstance(entry, dict):
            raw_click = entry.get("click")
            if raw_click is None or not isinstance(raw_click, (str, int, float)):
                sys.stderr.write(
                    f"warning: {panel_id} 第 {index} 项缺少 click，已跳过：{entry!r}\n"
                )
                skipped += 1
                continue
            click = str(raw_click)
            if click == "":
                # YAML 里用 {click: ""} 强制换行；面板网格不使用占位，跳过并明确提示。
                sys.stderr.write(f"warning: {panel_id} 第 {index} 项 click 为空占位，已跳过\n")
                skipped += 1
                continue
            raw_label = entry.get("label")
            label = str(raw_label) if raw_label not in (None, "") else click
            items.append({"label": label, "text": click})
        else:
            sys.stderr.write(
                f"warning: {panel_id} 第 {index} 项类型不支持（{type(entry).__name__}），已跳过\n"
            )
            skipped += 1
    return items, skipped


def _symbol_items(keys) -> tuple[list[dict[str, str]], int]:
    items: list[dict[str, str]] = []
    skipped = 0
    entries = []
    if isinstance(keys, dict):
        entries = [keys]
    elif isinstance(keys, list):
        entries = keys
    else:
        sys.stderr.write(f"warning: SYMBOL 面板的 keys 类型不支持：{type(keys).__name__}\n")
        return [], 1

    for index, entry in enumerate(entries):
        if not isinstance(entry, dict):
            sys.stderr.write(f"warning: SYMBOL 第 {index} 项不是映射，已跳过：{entry!r}\n")
            skipped += 1
            continue
        for label_raw, code_raw in entry.items():
            label = str(label_raw)
            code = str(code_raw)
            if not label or not code:
                sys.stderr.write(f"warning: SYMBOL 第 {index} 项为空，已跳过：{entry!r}\n")
                skipped += 1
                continue
            items.append({"label": label, "text": code})
    return items, skipped


def build_document(data: dict) -> dict:
    liquid = data.get("liquid_keyboard")
    if not isinstance(liquid, dict):
        raise SystemExit("error: mytrime.trime.yaml 缺少 liquid_keyboard")
    order = liquid.get("keyboards")
    if not isinstance(order, list) or not order:
        raise SystemExit("error: liquid_keyboard.keyboards 不是非空列表")

    panels: list[dict] = []
    for raw_id in order:
        panel_id = str(raw_id)
        raw_panel = liquid.get(panel_id)
        if not isinstance(raw_panel, dict):
            sys.stderr.write(f"warning: 键盘 {panel_id} 不是映射，已跳过\n")
            continue
        panel_type = str(raw_panel.get("type") or "").upper()
        if panel_type not in KNOWN_TYPES:
            sys.stderr.write(
                f"warning: 面板 {panel_id} 的类型 {panel_type!r} 未识别，已跳过\n"
            )
            continue
        if panel_type == "TABS":
            print(f"[忽略] {panel_id} (TABS)：面板 Tab 容器")
            continue

        name = str(raw_panel.get("name") or panel_id)
        keys = raw_panel.get("keys")
        skipped = 0

        if panel_type == "HISTORY":
            items = []
        elif panel_type == "SYMBOL":
            items, skipped = _symbol_items(keys)
        elif panel_type == "SINGLE":
            if isinstance(keys, str):
                items = _string_items(keys)
            elif isinstance(keys, list):
                items, skipped = _list_items(keys, panel_id)
            else:
                raise SystemExit(
                    f"error: 面板 {panel_id} 的 SINGLE keys 既不是字符串也不是列表："
                    f"{type(keys).__name__}"
                )
        else:  # VAR_LENGTH：按列表处理，保留类型让 UI 自适应文字宽度
            if isinstance(keys, str):
                items = _string_items(keys)
            elif isinstance(keys, list):
                items, skipped = _list_items(keys, panel_id)
            else:
                sys.stderr.write(
                    f"warning: 面板 {panel_id} ({panel_type}) 的 keys 类型不支持，已跳过\n"
                )
                continue

        panels.append({
            "id": panel_id,
            "name": name,
            "type": panel_type,
            "items": items,
        })
        print(f"[面板] {panel_id} ({panel_type}) name={name}: {len(items)} 条")
        if skipped:
            print(f"       {panel_id}: 跳过 {skipped} 条空/无效条目")

    if not panels:
        raise SystemExit("error: 没有可生成的面板")

    return {
        "schemaVersion": SCHEMA_VERSION,
        "generatedFrom": "app/src/main/assets/shared/mytrime.trime.yaml",
        "generator": "ios/Scripts/gen-symbol-panels.py",
        "panels": panels,
    }


def load_yaml(path: Path) -> dict:
    if not path.is_file():
        raise SystemExit(f"error: 找不到 {path}")
    with path.open("rb") as handle:
        data = yaml.safe_load(handle)
    if not isinstance(data, dict):
        raise SystemExit(f"error: {path} 顶层不是映射")
    return data


def main(argv: list[str]) -> int:
    _self_test_graphemes()
    yaml_path = Path(argv[1]) if len(argv) > 1 else DEFAULT_YAML
    output_path = Path(argv[2]) if len(argv) > 2 else DEFAULT_OUTPUT

    document = build_document(load_yaml(yaml_path))
    text = json.dumps(document, indent=2, ensure_ascii=False) + "\n"

    output_path.parent.mkdir(parents=True, exist_ok=True)
    with output_path.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)

    print(
        f"已生成 {output_path}（{len(document['panels'])} 个面板，"
        f"{sum(len(p['items']) for p in document['panels'])} 条，"
        f"{len(text.encode('utf-8'))} 字节）"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
