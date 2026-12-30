#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
"""把共享数据里的安卓 Trime 键盘布局转成 iOS 用的 JSON。

数据源（唯一一份，不复制进 ios/）：
    app/src/main/assets/shared/mytrime.trime.yaml
        preset_keyboards.default / letter / number
        preset_keys

输出：
    ios/MyTrimeKeyboard/Resources/keyboard_layouts.json
        * 缩进 2、键排序、结尾换行：重复运行逐字节一致；
        * 校验 preset_keyboards.letter 与 default 除逗号 long_click 外无漂移；
        * 遇到映射表之外的动作直接报错退出，不静默丢弃。

用法：
    python3 -I ios/Scripts/gen-keyboard-layouts.py [--yaml PATH] [--output PATH]
"""

from __future__ import annotations

import argparse
from copy import deepcopy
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

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_YAML = REPO_ROOT / "app/src/main/assets/shared/mytrime.trime.yaml"
DEFAULT_OUTPUT = REPO_ROOT / "ios/MyTrimeKeyboard/Resources/keyboard_layouts.json"

SCHEMA_VERSION = 1

NAMED_ACTIONS: dict[str, dict] = {
    "BackSpace": {"type": "backspace"},
    "Return": {"type": "return"},
    "space": {"type": "space"},
    "space1": {"type": "space"},
    "Shift_L": {"type": "shift"},
    "Escape": {"type": "escape"},
    "Clear": {"type": "clear"},
    "Left": {"type": "cursor", "value": -1},
    "Right": {"type": "cursor", "value": 1},
    "Mode_switch": {"type": "toggle_ascii"},
    "Keyboard_number": {"type": "keyboard", "value": "number"},
    "Keyboard_default": {"type": "keyboard", "value": "default"},
    "Keyboard_defaulten": {"type": "english"},
    "mytrime_symbols": {"type": "panel", "value": "symbols"},
    "Keyboard_bqrw": {"type": "panel", "value": "symbols"},
    "clipboard_window": {"type": "panel", "value": "clipboard"},
    "Menu": {"type": "next_schema"},
    "Hide": {"type": "dismiss"},
    "cut": {"type": "edit", "value": "cut"},
    "copy": {"type": "edit", "value": "copy"},
    "paste": {"type": "edit", "value": "paste"},
    "paste_clip": {"type": "edit", "value": "paste"},
}

DATE_ACTIONS = {"Date", "Time"}

GESTURE_FIELDS: tuple[tuple[str, str], ...] = (
    ("long_click", "long_press"),
    ("swipe_up", "swipe_up"),
    ("swipe_down", "swipe_down"),
    ("swipe_left", "swipe_left"),
    ("swipe_right", "swipe_right"),
)

COLOR_FIELDS: tuple[tuple[str, str], ...] = (
    ("key_back_color", "back"),
    ("key_text_color", "text"),
    ("key_symbol_color", "symbol"),
    ("hilited_key_back_color", "hilited_back"),
    ("hilited_key_text_color", "hilited_text"),
)

SYMBOL_SUFFIX: dict[str, str] = {
    "-": "hyphen",
    "/": "slash",
    ":": "colon",
    ";": "semicolon",
    "(": "lparen",
    ")": "rparen",
    "¥": "yen",
    "&": "ampersand",
    "@": "at",
    '"': "quote",
    ".": "period",
    ",": "comma",
    "?": "question",
    "!": "exclam",
    "'": "apostrophe",
    "[": "lbracket",
    "]": "rbracket",
    "{": "lbrace",
    "}": "rbrace",
    "#": "hash",
    "%": "percent",
    "^": "caret",
    "*": "asterisk",
    "+": "plus",
    "=": "equal",
    "_": "underscore",
    "\\": "backslash",
    "|": "pipe",
    "~": "tilde",
    "<": "lt",
    ">": "gt",
    "€": "euro",
    "$": "dollar",
    "£": "pound",
    "·": "middot",
}

PAIR_ID_MAP: dict[str, str] = {
    "{}": "key.pair.brace",
    "[]": "key.pair.bracket",
    "()": "key.pair.paren",
}


TEXT_ID_MAP: dict[str, str] = {
    "，": "key.punct.comma",
    "。": "key.punct.period",
    "？": "key.punct.question",
    "！": "key.punct.exclam",
    "：": "key.punct.colon",
    "、": "key.punct.enumcomma",
}

# iOS 数字页在安卓 4×6 基础上于左侧加日常标点，改为 4×7：
# 左三列宽 12，数字与右侧功能键宽 16（安卓均为 16.6）。
# 被标点占位的 `{}`、`_` 与原长按符号都改挂在标点的长按上，不丢符号。
NUMBER_SYMBOL_WIDTH = 12
NUMBER_MAIN_WIDTH = 16
NUMBER_COLUMNS = 6


def apply_ios_number_punctuation(number_kb: dict) -> dict:
    """返回加入日常标点后的数字键盘（不改入参）；安卓布局变形时直接报错。"""
    source = deepcopy(number_kb)
    raw = source.get("keys")
    expected = [["{}{Left}", "+"], ["_", "-"], ["(){Left}", "*"], ["Keyboard_default", "/"]]
    if not isinstance(raw, list) or len(raw) != NUMBER_COLUMNS * len(expected):
        raise SystemExit("error: preset_keyboards.number 不再是 4×6，需更新 iOS 标点改写规则")
    rows = [raw[i:i + NUMBER_COLUMNS] for i in range(0, len(raw), NUMBER_COLUMNS)]
    actual = [[_normalize_raw_action(k.get("click")) for k in row[:2]] for row in rows]
    if actual != expected:
        raise SystemExit(f"error: preset_keyboards.number 左侧两列已变化：{actual!r}")

    style = {k: v for k, v in rows[0][0].items() if k in ("key_back_color", "key_text_color")}

    def punct(mark: str, ascii_mark: str, long_click: str) -> dict:
        return {"click": mark, "ascii_label": ascii_mark, "long_click": long_click, **style}

    left = [
        [punct("，", ",", "；"), punct("：", ":", "{}{Left}"), rows[0][1]],
        [punct("。", ".", "……"), punct("、", ";", "_"), rows[1][1]],
        [punct("？", "?", "【】{Left}"), rows[2][0], rows[2][1]],
        [rows[3][0], punct("！", "!", "[]{Left}"), rows[3][1]],
    ]
    keys: list[dict] = []
    for new_left, row in zip(left, rows):
        keys += [{**k, "width": NUMBER_SYMBOL_WIDTH} for k in new_left]
        keys += [{**k, "width": NUMBER_MAIN_WIDTH} for k in row[2:]]
    source["keys"] = keys
    return source


def load_yaml(path: Path) -> dict:
    if not path.is_file():
        raise SystemExit(f"error: 找不到 {path}")
    with path.open("rb") as handle:
        data = yaml.safe_load(handle)
    if not isinstance(data, dict):
        raise SystemExit(f"error: {path} 顶层不是映射")
    return data


def _normalize_raw_action(raw) -> str:
    if isinstance(raw, bool):
        raise SystemExit(f"error: 不支持的布尔动作值：{raw!r}")
    if isinstance(raw, int):
        return str(raw)
    if isinstance(raw, str):
        return raw
    raise SystemExit(f"error: 不支持的动作类型：{raw!r}")


def convert_action(raw, preset_keys: dict) -> dict:
    token = _normalize_raw_action(raw)
    if token in NAMED_ACTIONS:
        return deepcopy(NAMED_ACTIONS[token])
    if token in DATE_ACTIONS:
        pk = preset_keys.get(token)
        if not isinstance(pk, dict) or not isinstance(pk.get("option"), str):
            raise SystemExit(f"error: preset_keys.{token} 缺少字符串 option")
        return {"type": "date", "value": pk["option"]}
    if token.endswith("{Left}"):
        inner = token[: -len("{Left}")]
        if inner:
            return {"type": "pair", "value": inner}
    if len(token) == 1 and 0x20 <= ord(token) <= 0x7E:
        return {"type": "character", "value": token}
    if token and all(ord(ch) > 0x7F and ch.isprintable() for ch in token):
        return {"type": "text", "value": token}
    raise SystemExit(f"error: 未映射的动作 {token!r}")


def action_label(raw, preset_keys: dict) -> str:
    token = _normalize_raw_action(raw)
    pk = preset_keys.get(token)
    if isinstance(pk, dict):
        raw_label = pk.get("label")
        if raw_label not in (None, ""):
            label = str(raw_label)
            if label == "enter_labels":
                return "换行"
            return label
        states = pk.get("states")
        if isinstance(states, list) and states:
            return str(states[0])
    if token.endswith("{Left}"):
        return token[: -len("{Left}")]
    return token


def make_key_id(action: dict) -> str:
    action_type = action["type"]
    value = action.get("value")
    if action_type == "character":
        if value == ",":
            return "key.comma"
        if value == ".":
            return "key.period"
        if isinstance(value, str) and len(value) == 1 and value.isalnum():
            return f"key.{value}"
        if isinstance(value, str) and value in SYMBOL_SUFFIX:
            return f"key.symbol.{SYMBOL_SUFFIX[value]}"
        raise SystemExit(f"error: 字符 {value!r} 没有对应的 symbol id 后缀")
    if action_type == "pair":
        if value in PAIR_ID_MAP:
            return PAIR_ID_MAP[value]
        raise SystemExit(f"error: 成对符号 {value!r} 没有对应的 key.pair.* id")
    if action_type == "text" and value in TEXT_ID_MAP:
        return TEXT_ID_MAP[value]
    if action_type == "backspace":
        return "key.backspace"
    if action_type == "return":
        return "key.return"
    if action_type == "space":
        return "key.space"
    if action_type == "shift":
        return "key.shift"
    if action_type == "keyboard":
        if value == "number":
            return "key.layout.number"
        if value == "default":
            return "key.layout.chinese"
    if action_type == "english":
        return "key.layout.english"
    raise SystemExit(f"error: 无法为主动作 {action!r} 生成按键 id")


def verify_letter_no_drift(preset_keyboards: dict) -> None:
    default_kb = preset_keyboards.get("default")
    letter_kb = preset_keyboards.get("letter")
    if not isinstance(default_kb, dict) or not isinstance(letter_kb, dict):
        raise SystemExit("error: preset_keyboards 缺少 default 或 letter")
    if default_kb.get("width") != letter_kb.get("width"):
        raise SystemExit(
            f"error: preset_keyboards.letter 的 width ({letter_kb.get('width')}) "
            f"与 default ({default_kb.get('width')}) 不一致"
        )
    default_keys = default_kb.get("keys")
    letter_keys = letter_kb.get("keys")
    if not isinstance(default_keys, list) or not isinstance(letter_keys, list):
        raise SystemExit("error: preset_keyboards.default/letter 缺少 keys 列表")
    if len(default_keys) != len(letter_keys):
        raise SystemExit(
            f"error: preset_keyboards.letter 键数 ({len(letter_keys)}) "
            f"与 default ({len(default_keys)}) 不一致"
        )
    for idx, (d_key, l_key) in enumerate(zip(default_keys, letter_keys)):
        if d_key == l_key:
            continue
        if isinstance(d_key, dict) and isinstance(l_key, dict) and d_key.get("click") == ",":
            d_without_long = {k: v for k, v in d_key.items() if k != "long_click"}
            if d_without_long == l_key:
                continue
        raise SystemExit(
            f"error: preset_keyboards.letter 在第 {idx} 项与 default 发生非预期漂移："
            f"default={d_key!r} vs letter={l_key!r}"
        )


def build_key_item(entry: dict, width, preset_keys: dict) -> dict:
    raw_click = entry["click"]
    click_token = _normalize_raw_action(raw_click)
    if click_token == "select_all":
        raise SystemExit("error: click 动作不能是 select_all")
    click_action = convert_action(raw_click, preset_keys)
    key_id = make_key_id(click_action)

    click_lbl = action_label(raw_click, preset_keys)
    raw_label = entry.get("label")
    if raw_label not in (None, ""):
        stripped = str(raw_label).strip()
        label = stripped if stripped else str(raw_label)
    else:
        label = click_lbl

    # 先处理 long_click，以便同键有非 select_all 长按时替换 select_all 手势。
    gestures: dict[str, dict] = {}
    long_press_action: dict | None = None
    long_press_label: str | None = None
    if entry.get("long_click") not in (None, ""):
        raw_long = entry["long_click"]
        if _normalize_raw_action(raw_long) != "select_all":
            long_press_action = convert_action(raw_long, preset_keys)
            long_press_label = action_label(raw_long, preset_keys)
            gestures["long_press"] = long_press_action

    for yaml_field, json_field in GESTURE_FIELDS:
        if yaml_field == "long_click":
            continue
        raw_val = entry.get(yaml_field)
        if raw_val in (None, ""):
            continue
        if _normalize_raw_action(raw_val) == "select_all":
            if long_press_action is not None:
                gestures[json_field] = deepcopy(long_press_action)
            continue
        gestures[json_field] = convert_action(raw_val, preset_keys)

    # 安卓 KeyView 对 Shift 长按固定为锁定大写，YAML 里不写，这里补成显式手势。
    if click_action["type"] == "shift":
        gestures.setdefault("long_press", {"type": "shift_lock"})

    colors: dict[str, str] = {}
    for yaml_field, json_field in COLOR_FIELDS:
        val = entry.get(yaml_field)
        if isinstance(val, str) and val:
            colors[json_field] = val

    item: dict = {
        "action": click_action,
        "colors": colors,
        "gestures": gestures,
        "id": key_id,
        "label": label,
        "width": width,
    }

    if click_lbl != label:
        item["ascii_label"] = click_lbl
    if entry.get("ascii_label") not in (None, ""):
        item["ascii_label"] = str(entry["ascii_label"])

    raw_label_symbol = entry.get("label_symbol")
    if raw_label_symbol not in (None, ""):
        item["symbol_label"] = str(raw_label_symbol)
    elif long_press_label is not None:
        item["symbol_label"] = long_press_label

    raw_composing = entry.get("composing")
    if raw_composing not in (None, ""):
        comp_token = _normalize_raw_action(raw_composing)
        if comp_token == "select_all":
            raise SystemExit("error: composing 动作不能是 select_all")
        item["composing_action"] = convert_action(raw_composing, preset_keys)
        item["composing_label"] = action_label(raw_composing, preset_keys)

    if entry.get("key_text_size") is not None:
        item["text_size"] = entry["key_text_size"]
    if entry.get("symbol_text_size") is not None:
        item["symbol_size"] = entry["symbol_text_size"]

    pk_click = preset_keys.get(click_token)
    if isinstance(pk_click, dict):
        if pk_click.get("repeatable") is True:
            item["repeatable"] = True
        if pk_click.get("slide_cursor") is True:
            item["slide_cursor"] = True

    return item


def build_keyboard(kb_name: str, kb: dict, preset_keys: dict) -> dict:
    if not isinstance(kb, dict):
        raise SystemExit(f"error: preset_keyboards.{kb_name} 不是映射")
    default_width = kb.get("width")
    if not isinstance(default_width, (int, float)) or isinstance(default_width, bool) or default_width <= 0:
        raise SystemExit(f"error: preset_keyboards.{kb_name} 缺少合法的 width：{default_width!r}")
    raw_keys = kb.get("keys")
    if not isinstance(raw_keys, list) or not raw_keys:
        raise SystemExit(f"error: preset_keyboards.{kb_name}.keys 不是非空列表")

    rows: list[dict] = []
    current_items: list[dict] = []
    current_width = 0.0
    seen_ids: set[str] = set()

    for idx, entry in enumerate(raw_keys):
        if not isinstance(entry, dict):
            raise SystemExit(f"error: {kb_name}.keys[{idx}] 不是映射：{entry!r}")
        width = entry.get("width", default_width)
        if not isinstance(width, (int, float)) or isinstance(width, bool) or width <= 0:
            raise SystemExit(f"error: {kb_name}.keys[{idx}] 宽度非法：{width!r}")

        if current_items and round(current_width + float(width), 6) > 100.0:
            rows.append({"items": current_items})
            current_items = []
            current_width = 0.0

        if entry.get("click") is None:
            item: dict = {"spacer": width}
        else:
            item = build_key_item(entry, width, preset_keys)
            key_id = item["id"]
            if key_id in seen_ids:
                raise SystemExit(f"error: 键盘 {kb_name} 内存在重复按键 id：{key_id}")
            seen_ids.add(key_id)

        current_items.append(item)
        current_width = round(current_width + float(width), 6)

    if current_items:
        rows.append({"items": current_items})

    return {"rows": rows}


def build_document(data: dict, generated_from: str) -> dict:
    preset_keyboards = data.get("preset_keyboards")
    if not isinstance(preset_keyboards, dict):
        raise SystemExit("error: mytrime.trime.yaml 缺少 preset_keyboards")
    preset_keys = data.get("preset_keys")
    if not isinstance(preset_keys, dict):
        raise SystemExit("error: mytrime.trime.yaml 缺少 preset_keys")

    verify_letter_no_drift(preset_keyboards)

    number_kb = preset_keyboards.get("number")
    if not isinstance(number_kb, dict):
        raise SystemExit("error: preset_keyboards 缺少 number")
    sources = {
        "default": preset_keyboards.get("default"),
        "number": apply_ios_number_punctuation(number_kb),
    }
    keyboards = {name: build_keyboard(name, kb, preset_keys) for name, kb in sources.items()}
    return {
        "generated_from": generated_from,
        "keyboards": keyboards,
        "schema_version": SCHEMA_VERSION,
    }


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="生成 iOS 键盘布局 JSON")
    parser.add_argument("--yaml", type=Path, default=DEFAULT_YAML, help="Trime 主题 YAML 路径")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT, help="输出 JSON 路径")
    return parser.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse_args(argv)
    yaml_path: Path = args.yaml
    output_path: Path = args.output

    try:
        generated_from = yaml_path.resolve().relative_to(REPO_ROOT).as_posix()
    except ValueError:
        generated_from = "app/src/main/assets/shared/mytrime.trime.yaml"

    document = build_document(load_yaml(yaml_path), generated_from=generated_from)
    text = json.dumps(document, indent=2, ensure_ascii=False, sort_keys=True) + "\n"

    output_path.parent.mkdir(parents=True, exist_ok=True)
    with output_path.open("w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)

    default_count = sum(
        len([i for i in r["items"] if "spacer" not in i])
        for r in document["keyboards"]["default"]["rows"]
    )
    number_count = sum(
        len([i for i in r["items"] if "spacer" not in i])
        for r in document["keyboards"]["number"]["rows"]
    )
    print(
        f"已生成 {output_path}（default: {default_count} 键, number: {number_count} 键, "
        f"{len(text.encode('utf-8'))} 字节）"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
