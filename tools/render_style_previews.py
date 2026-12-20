#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
render_style_previews.py — MusicIsland v1.7 白玻璃复刻页截图渲染脚本

用法（工程根目录 MusicIsland/ 下执行）：
    python3 tools/render_style_previews.py

依赖：
    - Playwright（python3 已装），浏览器可执行文件：/usr/local/bin/chromium
    - Pillow（读取 PNG 像素尺寸与文件大小）

产出（docs/screenshots/）：
    - style-01-white-glass.png   主界面复刻（row-01，唯一计入交付 images 清单）
    - v17-lockscreen-light.png   锁屏纯歌词卡 · 浅色
    - v17-lockscreen-dark.png    锁屏纯歌词卡 · 深色变体
    - v17-island-compact.png     灵动岛紧凑态
    - v17-island-minimal.png     灵动岛极简态
    - v17-island-expanded.png    灵动岛展开态（三行 + 三键）
    - v17-widget-small.png       Today 小组件 systemSmall
    - v17-widget-medium.png      Today 小组件 systemMedium
    - v17-widget-accessory.png   Today 小组件 accessoryRectangular
    - render-report.json         交付清单（images 仅主界面；v17 图列入 extra_images）

说明：
    - 色值 / 圆角 / 字号 / 间距取自 RootView.swift、LockScreenLyricsView.swift、
      IslandExpandedView.swift、IslandCompactViews.swift、MusicIslandWidget.swift、
      ThemeStyles.swift；本脚本不改任何 .swift。
    - 本机无 SF Pro：CSS 中以 Noto Sans CJK SC 近似替代。
    - device_scale_factor=2，保证文字锐利。
"""

import json
import os
import sys

from playwright.sync_api import sync_playwright

# ---------------------------------------------------------------------------
# 路径
# ---------------------------------------------------------------------------
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHOT_DIR = os.path.join(ROOT, "docs", "screenshots")
HTML_PATH = os.path.join(SHOT_DIR, "preview.html")
CHROMIUM = "/usr/local/bin/chromium"

# 交付主图：校验硬约束——render-report.json 的 images 清单 basename 必须恰好等于
# ["style-01-white-glass.png"]，不得新增其他 style-0N*.png。
ROWS = [
    ("row-01", "style-01-white-glass.png"),
]

# v1.7 附加区块预览（命名 v17-*.png，不匹配 style-0N 模式，校验允许）。
V17_BLOCKS = [
    ("v17-lockscreen-light", "v17-lockscreen-light.png"),
    ("v17-lockscreen-dark", "v17-lockscreen-dark.png"),
    ("v17-island-compact", "v17-island-compact.png"),
    ("v17-island-minimal", "v17-island-minimal.png"),
    ("v17-island-expanded", "v17-island-expanded.png"),
    ("v17-widget-small", "v17-widget-small.png"),
    ("v17-widget-medium", "v17-widget-medium.png"),
    ("v17-widget-accessory", "v17-widget-accessory.png"),
    ("v17-settings", "v17-settings.png"),
]

# 已下线风格的旧截图残留（存在即删除，校验 (h) 不允许残留）。
RETIRED_LEFTOVERS = [
    "styles-compare.png",
    "style-01-cine.png",
    "style-02-glass.png",
    "style-03-felt.png",
    "style-04-mono.png",
]


def cleanup_leftovers() -> None:
    for name in RETIRED_LEFTOVERS:
        p = os.path.join(SHOT_DIR, name)
        if os.path.exists(p):
            os.remove(p)
            print(f"[CLEAN] 删除已下线旧截图：{name}")


def stat_png(path: str) -> dict:
    from PIL import Image
    with Image.open(path) as im:
        w, h = im.size
    return {
        "path": os.path.relpath(path, ROOT).replace(os.sep, "/"),
        "width": w,
        "height": h,
        "bytes": os.path.getsize(path),
    }


def main() -> int:
    if not os.path.exists(HTML_PATH):
        print(f"[ERROR] 找不到复刻页：{HTML_PATH}", file=sys.stderr)
        return 1

    os.makedirs(SHOT_DIR, exist_ok=True)
    cleanup_leftovers()

    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=CHROMIUM)
        page = browser.new_page(
            viewport={"width": 1500, "height": 1200},
            device_scale_factor=2,
        )
        page.goto("file://" + HTML_PATH, wait_until="networkidle")
        # 等待 Noto 字体与布局稳定
        page.wait_for_timeout(400)

        shots = ROWS + V17_BLOCKS
        for el_id, filename in shots:
            el = page.locator(f"#{el_id}")
            out = os.path.join(SHOT_DIR, filename)
            el.screenshot(path=out)
            print(f"[OK] {out}")

        browser.close()

    # 再次清理：防止渲染过程中写入旧名残留
    cleanup_leftovers()

    try:
        images = [stat_png(os.path.join(SHOT_DIR, f)) for _, f in ROWS]
        extra_images = [stat_png(os.path.join(SHOT_DIR, f)) for _, f in V17_BLOCKS]
    except ImportError:
        print("[WARN] 未装 Pillow，跳过尺寸统计", file=sys.stderr)
        images, extra_images = [], []

    print("\n=== 交付 PNG 清单（images）===")
    for s in images:
        print(f"  {s['path']}\n      {s['width']}×{s['height']} px  {s['bytes']/1024:.1f} KB")
    print("\n=== v1.7 附加预览（extra_images）===")
    for s in extra_images:
        print(f"  {s['path']}\n      {s['width']}×{s['height']} px  {s['bytes']/1024:.1f} KB")

    report = {
        "generator": "tools/render_style_previews.py -> chromium @2x device_scale_factor",
        "theme": "whiteGlass",
        "note": "v1.7 唯一主题「苹果白色玻璃」；images 仅主界面复刻，v17-* 为附加区块预览",
        "images": images,
        "extra_images": extra_images,
    }
    with open(os.path.join(SHOT_DIR, "render-report.json"), "w", encoding="utf-8") as f:
        json.dump(report, f, ensure_ascii=False, indent=2)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
