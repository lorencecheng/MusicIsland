#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
MusicIsland 应用图标生成器（1024×1024，纯标准库，无第三方依赖）。

设计 v2：「白玻璃里的声波灵动岛」——
  · 通透白玻璃底：暖光（封面暖调）+ 冷光（系统蓝）+ 淡紫极光，竖向白→雾蓝；
  · 居中的黑曜石灵动岛胶囊：内部 7 根白色声波柱，中央最亮、两侧渐隐（歌词与声波的合体意象）；
  · 胶囊外缘镜面高光与柔和投影，下方一条细蓝进度胶囊 + 定位光点；
  · 无文字、无边框堆叠，保持 Apple 图标克制、留白与高级感。
与 ui-preview/logo.html 同一套坐标（1024 画布），在 CI 的 macOS runner 上用 python3 现生成，
避免通过文本通道推送二进制 PNG。

用法：python3 tools/generate_icon.py [输出路径]
"""
import math
import os
import struct
import sys
import zlib

S = 1024


def clamp(v, lo=0.0, hi=1.0):
    return lo if v < lo else hi if v > hi else v


def smooth(x):
    x = clamp(x)
    return x * x * (3 - 2 * x)


def mix(a, b, t):
    t = clamp(t)
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def hexc(h):
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


# ---------- 形状：圆角矩形的有符号距离（负值在内部） ----------

def sd_round_rect(px, py, cx, cy, hw, hh, r):
    qx = abs(px - cx) - (hw - r)
    qy = abs(py - cy) - (hh - r)
    ax = max(qx, 0.0)
    ay = max(qy, 0.0)
    return math.hypot(ax, ay) + min(max(qx, qy), 0.0) - r


def coverage(d):
    """d 为 SDF：内部（d<0）→1，外部（d>0）→0，1px 抗锯齿。"""
    return clamp(0.5 - d, 0.0, 1.0)


def radial(px, py, cx, cy, radius, color, strength):
    """径向光晕的（颜色, 覆盖权重）：中心 strength，边缘 0，二次衰减。"""
    d = math.hypot(px - cx, py - cy) / radius
    if d >= 1.0:
        return None
    w = (1.0 - d) ** 2 * strength
    return color, w


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else "icon-1024.png"
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)

    top = hexc("FFFFFF")
    mid = hexc("F1F5FC")
    bot = hexc("DAE5F6")
    warm = (255, 190, 118)
    cool = (96, 150, 255)
    violet = (172, 142, 255)

    # 灵动岛胶囊与 7 根声波柱（无文字，声波即歌词）
    isl_cx, isl_cy, isl_hw, isl_hh, isl_r = 512.0, 502.0, 338.0, 150.0, 150.0
    wave = [
        (-188.0, 24.0, 0.30),
        (-125.0, 46.0, 0.52),
        (-63.0, 72.0, 0.78),
        (0.0, 96.0, 1.00),
        (63.0, 72.0, 0.78),
        (125.0, 46.0, 0.52),
        (188.0, 24.0, 0.30),
    ]
    bars = [(512.0 + dx, 502.0, 15.0, hh, 15.0, (255, 255, 255), alpha) for dx, hh, alpha in wave]
    pulse_cy, pulse_hw, pulse_hh = 728.0, 150.0, 8.0
    fill_hw = 150.0 * 0.58

    rows = []
    for y in range(S):
        py = y + 0.5
        row = bytearray()
        # 竖向底色
        ty = py / S
        if ty < 0.46:
            base = mix(top, mid, ty / 0.46)
        else:
            base = mix(mid, bot, (ty - 0.46) / 0.54)

        for x in range(S):
            px = x + 0.5
            r, g, b = base

            # 四处光晕：暖（左上）→ 冷（右下）→ 淡紫（右上）→ 白（左下）
            for (cx, cy, rad, col, st) in (
                (0.14 * S, 0.05 * S, 660.0, warm, 0.72),
                (0.92 * S, 0.80 * S, 700.0, cool, 0.64),
                (0.82 * S, 0.12 * S, 520.0, violet, 0.22),
                (0.14 * S, 0.96 * S, 520.0, (255, 255, 255), 0.90),
            ):
                res = radial(px, py, cx, cy, rad, col, st)
                if res:
                    c, w = res
                    r = r + (c[0] - r) * w
                    g = g + (c[1] - g) * w
                    b = b + (c[2] - b) * w

            # 灵动岛的柔和投影：只画在胶囊之外（d > 0），向下偏移 42px 近大远小
            d = sd_round_rect(px, py, isl_cx, isl_cy, isl_hw, isl_hh, isl_r)
            ds = sd_round_rect(px, py, isl_cx, isl_cy + 42.0, isl_hw, isl_hh, isl_r)
            if d > 0.0 and ds < 96.0:
                sw = (1.0 - clamp((max(ds, 0.0)) / 96.0)) ** 2 * 0.44
                sr, sg, sb = 28.0, 44.0, 78.0
                r = r + (sr - r) * sw
                g = g + (sg - g) * sw
                b = b + (sb - b) * sw

            # 中央声波的白色柔光（画在胶囊之上、声波柱之下）
            dmid = sd_round_rect(px, py, 512.0, 502.0, 26.0, 96.0, 26.0)
            if 0.0 < dmid < 46.0:
                gw = (1.0 - dmid / 46.0) ** 2 * 34.0
                if d <= 0.0:
                    r = min(255.0, r + gw)
                    g = min(255.0, g + gw)
                    b = min(255.0, b + gw)

            # 灵动岛胶囊本体
            cov = coverage(d)
            if cov > 0.0:
                # 顶部微高光 → 中部近黑 → 底部纯黑
                vy = clamp((py - (isl_cy - isl_hh)) / (2 * isl_hh))
                if vy < 0.32:
                    gc = mix((30, 32, 38), (11, 12, 15), vy / 0.32)
                else:
                    gc = mix((11, 12, 15), (3, 3, 4), (vy - 0.32) / 0.68)
                r = r + (gc[0] - r) * cov
                g = g + (gc[1] - g) * cov
                b = b + (gc[2] - b) * cov
                # 胶囊顶部内缘的镜面高光（沿上沿一条柔亮反光）
                if d < 0.0 and py < isl_cy:
                    edge_d = -(d)  # 距胶囊边缘向内距离（粗略：对圆角矩形用 y 方向近似）
                    top_dist = py - (isl_cy - isl_hh)
                    if top_dist < 9.0:
                        hl = (1.0 - top_dist / 9.0) ** 2 * 0.20
                        r = min(255.0, r + 255.0 * hl)
                        g = min(255.0, g + 255.0 * hl)
                        b = min(255.0, b + 255.0 * hl)

            # 三条歌词条
            for (cx, cy, hw, hh, rad, col, alpha) in bars:
                db = sd_round_rect(px, py, cx, cy, hw, hh, rad)
                c2 = coverage(db)
                if c2 > 0.0:
                    a = alpha * c2
                    # 当前句用 白 → #F1F5FB 的轻微竖向渐变
                    if alpha >= 0.99:
                        t = clamp((py - (cy - hh)) / (2 * hh))
                        col2 = mix((255, 255, 255), (241, 245, 251), t)
                    else:
                        col2 = col
                    r = r + (col2[0] - r) * a
                    g = g + (col2[1] - g) * a
                    b = b + (col2[2] - b) * a

            # 底部进度胶囊：轨道（墨 10%）+ 已播 38%（#3AA0FF → #0071EC）+ 定位点
            dp = sd_round_rect(px, py, 512.0, pulse_cy, pulse_hw, pulse_hh, pulse_hh)
            cp = coverage(dp)
            if cp > 0.0:
                tr, tg, tb = 11.0, 13.0, 18.0
                a = 0.10 * cp
                r = r + (tr - r) * a
                g = g + (tg - g) * a
                b = b + (tb - b) * a
                # 填充
                df = sd_round_rect(px, py, 512.0 - pulse_hw + fill_hw, pulse_cy, fill_hw, pulse_hh, pulse_hh)
                cf = coverage(df)
                if cf > 0.0:
                    t = clamp((px - (512.0 - pulse_hw)) / fill_hw)
                    fc = mix((58, 160, 255), (0, 113, 236), t)
                    a2 = cf * cp
                    r = r + (fc[0] - r) * a2
                    g = g + (fc[1] - g) * a2
                    b = b + (fc[2] - b) * a2
                # 定位点
                dd = math.hypot(px - (512.0 - pulse_hw + 2.0 * fill_hw), py - pulse_cy) - 6.0
                cd = coverage(dd)
                if cd > 0.0:
                    a3 = cd * cp
                    r = r + (0 - r) * a3
                    g = g + (113 - g) * a3
                    b = b + (236 - b) * a3

            # 画布边缘 2px 玻璃内高光
            edge = min(px, S - px, py, S - py)
            if edge < 2.0:
                ew = (1.0 - edge / 2.0) * 0.85
                r = 255.0 + (r - 255.0) * (1 - ew)
                g = 255.0 + (g - 255.0) * (1 - ew)
                b = 255.0 + (b - 255.0) * (1 - ew)

            row += bytes((int(clamp(r, 0, 255) + 0.5), int(clamp(g, 0, 255) + 0.5), int(clamp(b, 0, 255) + 0.5)))

        rows.append(b"\x00" + bytes(row))

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(b"".join(rows), 9))
    png += chunk(b"IEND", b"")
    with open(out, "wb") as f:
        f.write(png)
    print("wrote", out, len(png), "bytes")


if __name__ == "__main__":
    main()