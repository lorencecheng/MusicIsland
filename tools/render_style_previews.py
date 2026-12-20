#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
render_style_previews.py — MusicIsland 两套视觉风格 1:1 复刻截图渲染脚本

用法（工程根目录 MusicIsland/ 下执行）：
    python3 tools/render_style_previews.py

依赖：
    - Playwright（python3 已装），浏览器可执行文件：/usr/local/bin/chromium（Chromium 146，已验证）
    - Pillow（读取 PNG 像素尺寸与文件大小）

产出（docs/screenshots/）：
    - preview.html                自包含复刻页（本脚本直接读取，不重新生成）
    - styles-compare.png          总对比图（2 行 + 表头 + 脚注）
    - style-01-cine.png           胶片沙龙 单行图
    - style-02-glass.png          液态玻璃 单行图

说明：
    - 色值 / 圆角 / 字号 / 间距 / 装饰层参数全部取自 Shared/IslandTheme.swift、
      MusicIslandLiveActivity/ThemeStyles.swift、IslandExpandedView.swift、
      IslandCompactViews.swift、LockScreenLyricsView.swift、MarqueeText.swift、
      MusicIsland/RootView.swift、ThemeGalleryView.swift；本脚本不改任何 .swift。
    - 本机无 SF Pro / New York：CSS 中以 Noto Sans CJK SC / Noto Serif CJK SC 近似替代。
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

ROWS = [
    ("row-01", "style-01-cine.png"),
    ("row-02", "style-02-glass.png"),
]
COMPARE = "styles-compare.png"


def main() -> int:
    if not os.path.exists(HTML_PATH):
        print(f"[ERROR] 找不到复刻页：{HTML_PATH}", file=sys.stderr)
        return 1

    os.makedirs(SHOT_DIR, exist_ok=True)

    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=CHROMIUM)
        page = browser.new_page(
            viewport={"width": 1500, "height": 1200},
            device_scale_factor=2,
        )
        page.goto("file://" + HTML_PATH, wait_until="networkidle")
        # 等待 Noto 字体与布局稳定
        page.wait_for_timeout(400)

        # 实测 MarqueeText 文本宽度 vs 容器宽（证明超宽行确实触发滚动）
        report = page.evaluate("() => window.__marqueeReport || []")
        print("=== MarqueeText 宽度实测（textWidth / container / shouldScroll）===")
        for r in report:
            print(
                f"  [{r['theme']:5s}] {r['size']:>2}pt  textWidth={r['textWidth']:.1f}px  "
                f"container={r['container']}px  scroll={r['shouldScroll']}"
            )

        # 总对比图
        compare_path = os.path.join(SHOT_DIR, COMPARE)
        page.locator("#board").screenshot(path=compare_path)
        print(f"[OK] {compare_path}")

        # 单风格行图
        for row_id, filename in ROWS:
            el = page.locator(f"#{row_id}")
            out = os.path.join(SHOT_DIR, filename)
            el.screenshot(path=out)
            print(f"[OK] {out}")

        browser.close()

    # 输出像素尺寸 / 文件大小清单
    try:
        from PIL import Image
    except ImportError:
        print("[WARN] 未装 Pillow，跳过尺寸统计", file=sys.stderr)
        return 0

    print("\n=== 交付 PNG 清单 ===")
    files = [COMPARE] + [f for _, f in ROWS]
    summary = []
    for name in files:
        p = os.path.join(SHOT_DIR, name)
        with Image.open(p) as im:
            w, h = im.size
        size = os.path.getsize(p)
        summary.append({"path": os.path.relpath(p, ROOT).replace(os.sep, "/"), "width": w, "height": h, "bytes": size})
        print(f"  {p}\n      {w}×{h} px  {size/1024:.1f} KB")

    with open(os.path.join(SHOT_DIR, "render-report.json"), "w", encoding="utf-8") as f:
        json.dump({"marquee": report, "images": summary}, f, ensure_ascii=False, indent=2)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
