# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later

from copy import deepcopy
from pathlib import Path
import unittest
import yaml


REPO_ROOT = Path(__file__).resolve().parents[3]
SHARED_DIR = REPO_ROOT / "app" / "src" / "main" / "assets" / "shared"
OVERRIDE_DIR = REPO_ROOT / "ios" / "RimeData"


def load_yaml(path: Path) -> dict:
    with path.open("r", encoding="utf-8") as handle:
        data = yaml.safe_load(handle)
    if not isinstance(data, dict):
        raise AssertionError(f"{path} did not parse to a mapping")
    return data


def find_switch(schema: dict, name: str) -> dict:
    switches = schema.get("switches")
    if not isinstance(switches, list):
        raise AssertionError("schema missing switches list")
    for item in switches:
        if isinstance(item, dict) and item.get("name") == name:
            return item
    raise AssertionError(f"switch {name!r} not found")


class RimeOverridesTest(unittest.TestCase):

    def test_flypy_override_emoji_reset_is_zero(self) -> None:
        override = load_yaml(OVERRIDE_DIR / "double_pinyin_flypy.schema.yaml")
        emoji_switch = find_switch(override, "emoji")
        self.assertEqual(emoji_switch.get("reset"), 0)
        self.assertIn("simplifier@emoji", override["engine"]["filters"])
        self.assertIn("emoji", override)

    def test_tigress_override_emoji_reset_is_zero(self) -> None:
        override = load_yaml(OVERRIDE_DIR / "tigress.schema.yaml")
        emoji_switch = find_switch(override, "emoji")
        self.assertEqual(emoji_switch.get("reset"), 0)
        self.assertIn("simplifier@emoji", override["engine"]["filters"])
        self.assertIn("emoji", override)

    def test_flypy_override_matches_shared_except_emoji_and_dictionary(self) -> None:
        shared = load_yaml(SHARED_DIR / "double_pinyin_flypy.schema.yaml")
        override = load_yaml(OVERRIDE_DIR / "double_pinyin_flypy.schema.yaml")

        expected = deepcopy(shared)
        find_switch(expected, "emoji")["reset"] = 0
        expected["translator"]["dictionary"] = "mytrime_pinyin"
        expected["translator"]["user_dict"] = "pinyin_simp"

        self.assertEqual(override, expected)


if __name__ == "__main__":
    unittest.main()
