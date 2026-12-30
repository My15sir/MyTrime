# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later

from copy import deepcopy
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import yaml


REPO_ROOT = Path(__file__).resolve().parents[3]
SCRIPT_PATH = REPO_ROOT / "ios" / "Scripts" / "gen-keyboard-layouts.py"
THEME_YAML = REPO_ROOT / "app" / "src" / "main" / "assets" / "shared" / "mytrime.trime.yaml"
OUTPUT_JSON = REPO_ROOT / "ios" / "MyTrimeKeyboard" / "Resources" / "keyboard_layouts.json"


def run_generator(yaml_path: Path, output_path: Path) -> subprocess.CompletedProcess[str]:
    env = os.environ.copy()
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    return subprocess.run(
        [
            sys.executable,
            "-I",
            str(SCRIPT_PATH),
            "--yaml",
            str(yaml_path),
            "--output",
            str(output_path),
        ],
        capture_output=True,
        text=True,
        env=env,
    )


def row_width(row: dict) -> float:
    total = 0.0
    for item in row["items"]:
        if "spacer" in item:
            total += float(item["spacer"])
        else:
            total += float(item["width"])
    return round(total, 6)


def keys(row: dict) -> list[dict]:
    return [item for item in row["items"] if "spacer" not in item]


class GenKeyboardLayoutsTest(unittest.TestCase):
    _generated: dict | None = None
    _generated_bytes: bytes | None = None

    @classmethod
    def _ensure_generated(cls) -> tuple[dict, bytes]:
        if cls._generated is None or cls._generated_bytes is None:
            with tempfile.TemporaryDirectory() as tmpdir:
                out_path = Path(tmpdir) / "keyboard_layouts.json"
                proc = run_generator(THEME_YAML, out_path)
                if proc.returncode != 0:
                    raise AssertionError(
                        f"generator failed (exit {proc.returncode}):\n"
                        f"stdout:\n{proc.stdout}\nstderr:\n{proc.stderr}"
                    )
                raw_bytes = out_path.read_bytes()
                cls._generated_bytes = raw_bytes
                cls._generated = json.loads(raw_bytes.decode("utf-8"))
        return cls._generated, cls._generated_bytes

    def kb(self, name: str) -> list[dict]:
        data, _ = self._ensure_generated()
        return data["keyboards"][name]["rows"]

    def key(self, kb_name: str, key_id: str) -> dict:
        for row in self.kb(kb_name):
            for item in keys(row):
                if item["id"] == key_id:
                    return item
        raise AssertionError(f"key {key_id!r} not found in keyboard {kb_name!r}")

    def test_default_row_widths(self) -> None:
        self.assertEqual([row_width(r) for r in self.kb("default")], [100, 95, 100, 100])

    def test_number_is_4_rows_of_7(self) -> None:
        self.assertEqual([len(keys(r)) for r in self.kb("number")], [7, 7, 7, 7])
        self.assertEqual([row_width(r) for r in self.kb("number")], [100, 100, 100, 100])

    def test_number_left_columns_have_daily_punctuation(self) -> None:
        labels = [[k["label"] for k in keys(r)[:3]] for r in self.kb("number")]
        self.assertEqual(
            labels,
            [["，", "：", "+"], ["。", "、", "-"], ["？", "()", "*"], ["返回", "！", "/"]],
        )
        comma = self.key("number", "key.punct.comma")
        self.assertEqual(comma["action"], {"type": "text", "value": "，"})
        self.assertEqual(comma["ascii_label"], ",")

    def test_number_keeps_every_android_symbol(self) -> None:
        reachable = set()
        for row in self.kb("number"):
            for item in keys(row):
                for action in [item["action"], *item["gestures"].values()]:
                    reachable.add(action.get("value"))
        for symbol in ["{}", "【】", "_", "[]", "()", "@", "+", "#", "-", "%", "*", "±",
                       "/", "\\", ".", "=", "≠", ":"]:
            self.assertIn(symbol, reachable)

    def test_k_gestures(self) -> None:
        g = self.key("default", "key.k")["gestures"]
        self.assertEqual(g["swipe_up"], {"type": "pair", "value": '""'})
        self.assertEqual(g["swipe_left"], {"type": "character", "value": '"'})
        self.assertEqual(g["swipe_right"], {"type": "character", "value": '"'})
        self.assertEqual(g["long_press"], {"type": "pair", "value": '""'})

    def test_select_all_replaced(self) -> None:
        self.assertEqual(
            self.key("default", "key.a")["gestures"]["swipe_up"],
            {"type": "character", "value": "="},
        )
        key_7 = self.key("number", "key.7")
        self.assertNotIn("long_press", key_7["gestures"])
        self.assertNotIn("symbol_label", key_7)

    def test_date_option_keeps_spaces(self) -> None:
        self.assertEqual(
            self.key("default", "key.d")["gestures"]["long_press"],
            {"type": "date", "value": " yyyy-MM-dd "},
        )
        self.assertEqual(
            self.key("default", "key.d")["gestures"]["swipe_up"],
            {"type": "date", "value": "HH:mm:ss"},
        )

    def test_shift_composing_is_escape(self) -> None:
        shift = self.key("default", "key.shift")
        self.assertEqual(shift["composing_action"], {"type": "escape"})
        self.assertEqual(shift["composing_label"], "取消")

    def test_shift_long_press_locks(self) -> None:
        shift = self.key("default", "key.shift")
        self.assertEqual(shift["gestures"], {"long_press": {"type": "shift_lock"}})
        self.assertNotIn("symbol_label", shift)

    def test_space_and_backspace_metadata(self) -> None:
        space = self.key("default", "key.space")
        self.assertTrue(space.get("slide_cursor"))
        self.assertEqual(space["width"], 38)
        self.assertEqual(space["gestures"]["long_press"], {"type": "toggle_ascii"})
        self.assertEqual(space["gestures"]["swipe_left"], {"type": "cursor", "value": -1})
        self.assertEqual(space["gestures"]["swipe_right"], {"type": "cursor", "value": 1})

        backspace = self.key("default", "key.backspace")
        self.assertTrue(backspace.get("repeatable"))
        self.assertEqual(backspace["gestures"]["swipe_left"], {"type": "clear"})

    def test_unknown_action_fails(self) -> None:
        with THEME_YAML.open("r", encoding="utf-8") as handle:
            doc = yaml.safe_load(handle)
        mutated = deepcopy(doc)
        mutated["preset_keyboards"]["default"]["keys"][0]["click"] = "NoSuchAction"

        with tempfile.TemporaryDirectory() as tmpdir:
            tmp_yaml = Path(tmpdir) / "bad.yaml"
            tmp_out = Path(tmpdir) / "out.json"
            with tmp_yaml.open("w", encoding="utf-8") as handle:
                yaml.safe_dump(mutated, handle, allow_unicode=True)

            proc = run_generator(tmp_yaml, tmp_out)
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("NoSuchAction", proc.stderr)

    def test_letter_drift_fails(self) -> None:
        with THEME_YAML.open("r", encoding="utf-8") as handle:
            doc = yaml.safe_load(handle)
        mutated = deepcopy(doc)
        mutated["preset_keyboards"]["letter"]["keys"][0]["long_click"] = "9"

        with tempfile.TemporaryDirectory() as tmpdir:
            tmp_yaml = Path(tmpdir) / "drift.yaml"
            tmp_out = Path(tmpdir) / "out.json"
            with tmp_yaml.open("w", encoding="utf-8") as handle:
                yaml.safe_dump(mutated, handle, allow_unicode=True)

            proc = run_generator(tmp_yaml, tmp_out)
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("letter", proc.stderr)

    def test_output_is_deterministic(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            out1 = Path(tmpdir) / "run1.json"
            out2 = Path(tmpdir) / "run2.json"
            proc1 = run_generator(THEME_YAML, out1)
            proc2 = run_generator(THEME_YAML, out2)
            self.assertEqual(proc1.returncode, 0, proc1.stderr)
            self.assertEqual(proc2.returncode, 0, proc2.stderr)
            bytes1 = out1.read_bytes()
            bytes2 = out2.read_bytes()
            self.assertEqual(bytes1, bytes2)
            self.assertTrue(OUTPUT_JSON.is_file(), f"missing committed JSON: {OUTPUT_JSON}")
            self.assertEqual(bytes1, OUTPUT_JSON.read_bytes())


if __name__ == "__main__":
    unittest.main()
