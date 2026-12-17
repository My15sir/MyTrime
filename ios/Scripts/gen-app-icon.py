#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 MyTrime contributors
#
# SPDX-License-Identifier: GPL-3.0-or-later
"""由 Android 的 Play Store 图标生成 iOS AppIcon（1024×1024，无 alpha）。

去 alpha 策略：统一铺白底再合成。源图（app/src/main/ic_app_icon-playstore.png）
alpha 通道全为 255（完全不透明），铺白与直接丢弃 alpha 的像素结果一致；保留
合成步骤是为了避免将来替换源图时透明区域变黑。
"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image

REPO_ROOT = Path(__file__).resolve().parents[2]
SOURCE = REPO_ROOT / "app/src/main/ic_app_icon-playstore.png"
ASSETS_DIR = REPO_ROOT / "ios/MyTrime/Assets.xcassets"
ICON_SET_DIR = ASSETS_DIR / "AppIcon.appiconset"
ICON_PATH = ICON_SET_DIR / "AppIcon-1024.png"
SIZE = (1024, 1024)
BACKGROUND = (255, 255, 255)


def write_json(path: Path, payload: dict) -> None:
    path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main() -> None:
    if not SOURCE.is_file():
        raise SystemExit(f"找不到源图标：{SOURCE}")

    ICON_SET_DIR.mkdir(parents=True, exist_ok=True)

    with Image.open(SOURCE) as image:
        rgba = image.convert("RGBA")
        # 去 alpha：先铺白底，再用 alpha 蒙版合成。
        canvas = Image.new("RGB", rgba.size, BACKGROUND)
        canvas.paste(rgba, mask=rgba.getchannel("A"))
        if canvas.size != SIZE:
            canvas = canvas.resize(SIZE, Image.Resampling.LANCZOS)
        # 不写时间戳等元数据，保证重复运行字节一致。
        canvas.save(ICON_PATH, format="PNG", optimize=True, compress_level=9)

    write_json(
        ASSETS_DIR / "Contents.json",
        {
            "info": {
                "author": "xcode",
                "version": 1,
            }
        },
    )
    write_json(
        ICON_SET_DIR / "Contents.json",
        {
            "images": [
                {
                    "filename": ICON_PATH.name,
                    "idiom": "universal",
                    "platform": "ios",
                    "size": "1024x1024",
                }
            ],
            "info": {
                "author": "xcode",
                "version": 1,
            },
        },
    )
    print(f"生成 {ICON_PATH.relative_to(REPO_ROOT)}（{ICON_PATH.stat().st_size} 字节）")


if __name__ == "__main__":
    main()
