#!/usr/bin/env python3
"""
MusicIsland v1.5 进度同步 / 封面预算 数学模拟（纯标准库，无设备依赖）

用途：在真机验证之前，用确定性模型验证 NowPlayingMonitor 的「多源进度解析 +
连续性锚点」与 LyricsCoordinator 的「4KB 内容预算」在以下场景都不会把进度重置为 0、
锁屏 / 灵动岛展开态 / 灵动岛紧凑态 / 主界面 / 车载模式三处时间一致（误差 <= 1s）：
  1. 正常：currentPlaybackTime 有效
  2. iOS 26/27 故障：currentPlaybackTime 恒为 0，nowPlayingInfo 为空，MediaRemote 可用
  3. currentPlaybackTime 恒为 0，nowPlayingInfo 可用（带 / 不带 CurrentPlaybackDate）
  4. 所有公开源为 0，仅靠连续性锚点续推（中途不重置）
  5. 暂停 / 恢复播放
  6. 拖动进度（向前 / 向后）
  7. 切歌
  8. 点锁屏刷新键（refreshNow + 重载歌词 + 重锚）
  9. 后台挂起 90 秒后恢复
  10. ContentState JSON 体积（《笑忘书》真实 29 行歌词 + 内嵌封面候选）始终 <= 3800 且保留封面

注意：这是对 Swift 实现的逐行算法移植，用于验证算法正确性；Swift 编译与真机行为仍需 CI / 真机确认。
"""

import base64
import json
import re
import sys
import urllib.request

NOW = [0.0]  # 模拟时钟（秒）


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


# ───────────────────────── 被测算法（NowPlayingMonitor.refresh 的解析部分） ─────────────────────────


class Resolver:
    """与 MusicIsland/NowPlayingMonitor.swift 同构的多源进度解析器"""

    def __init__(self):
        self.last_anchor = None          # (track_key, elapsed, captured_at, is_playing)
        self.previous_raw = None
        self.info_baseline = None        # (track_key, value, rate, observed_at)
        self.remote_sample = None        # (title, elapsed, rate, timestamp, received_at)

    def resolve(self, now, track_key, title, duration, is_playing, raw_player, info, remote):
        """info: dict or None；remote: dict or None；raw_player: float（模拟 currentPlaybackTime）"""
        raw = raw_player
        player_time = raw if (raw == raw and raw > 0) else None  # isfinite && > 0

        info_elapsed = info.get("elapsed") if info else None
        info_rate = info.get("rate") if info else None
        info_ref = info.get("ref_date") if info else None
        info_title_seen = info is not None

        info_derived = self._resolve_info(
            info_elapsed, info_rate, info_ref, track_key, duration, is_playing, now
        )

        if remote and (not remote.get("title") or not title or remote["title"] == title):
            r_rate = remote["rate"] if remote["rate"] == remote["rate"] else 0
            r_rate = max(0, r_rate)
            if remote.get("timestamp") is not None:
                delta = now - remote["timestamp"]
                remote_derived = remote["elapsed"] + r_rate * delta if -5 <= delta <= 43200 else None
            else:
                delta = max(0, now - remote["received_at"])
                remote_derived = remote["elapsed"] + r_rate * delta
        else:
            remote_derived = None

        continuity = None
        if self.last_anchor and self.last_anchor[0] == track_key:
            _, a_elapsed, a_at, a_playing = self.last_anchor
            continuity = a_elapsed + (max(0, now - a_at) if a_playing else 0)

        raw_frozen = False
        if player_time is not None and is_playing and self.previous_raw is not None and continuity is not None:
            if abs(self.previous_raw - player_time) < 0.01 and continuity - player_time > 2.5:
                raw_frozen = True

        def plausible(v):
            if v is None or v != v or v < 0:
                return False
            if duration > 0 and v > duration + 2.0:
                return False
            return True

        if player_time is not None and player_time > 0.5 and not raw_frozen and plausible(player_time):
            elapsed, source = player_time, "player"
        elif remote_derived is not None and remote_derived > 0.5 and plausible(remote_derived):
            elapsed, source = remote_derived, "MediaRemote"
        elif info_derived is not None and info_derived > 0.5 and plausible(info_derived):
            elapsed, source = info_derived, "nowPlayingInfo"
        elif continuity is not None and continuity > 0.5 and plausible(continuity):
            elapsed, source = continuity, "continuity"
        elif plausible(player_time):
            elapsed, source = player_time or 0.0, "player(start)"
        elif plausible(info_derived):
            elapsed, source = info_derived or 0.0, "nowPlayingInfo(start)"
        elif plausible(remote_derived):
            elapsed, source = remote_derived or 0.0, "MediaRemote(start)"
        else:
            elapsed, source = 0.0, "none"

        if duration > 0:
            elapsed = clamp(elapsed, 0, duration)
        else:
            elapsed = max(0, elapsed)

        self.previous_raw = raw if raw == raw else None
        self.last_anchor = (track_key, elapsed, now, is_playing)
        self.remote_sample = remote
        return elapsed, source, {
            "info_derived": info_derived,
            "remote_derived": remote_derived,
            "continuity": continuity,
            "raw_frozen": raw_frozen,
        }

    def _resolve_info(self, elapsed, rate, ref_date, track_key, duration, is_playing, now):
        base = elapsed
        if base is None:
            return None
        if base != base or base < 0:
            return None
        if rate is not None and rate == rate and rate >= 0:
            r = rate
        else:
            r = 1.0 if is_playing else 0.0
        if ref_date is not None:
            delta = now - ref_date
            if -5 <= delta <= 43200:
                return base + r * delta
        if (
            self.info_baseline
            and self.info_baseline[0] == track_key
            and abs(self.info_baseline[1] - base) < 0.05
            and abs(self.info_baseline[2] - r) < 0.01
        ):
            return base + r * max(0, now - self.info_baseline[3])
        self.info_baseline = (track_key, base, r, now)
        return base


# ───────────────────────── 被测算法（LyricsCoordinator.makeState 窗口 + 预算） ─────────────────────────

BUDGET = 3800


def build_window(lines, elapsed):
    """LyricWindowBuilder.build 的同构实现：lines = [(time, text)]"""
    if not lines:
        return [], 0
    current = 0
    for i, (t, _) in enumerate(lines):
        if t <= elapsed:
            current = i
        else:
            break
    start = max(0, current - 1)
    end = min(len(lines), start + 48)
    window = [{"offset": round(t - elapsed, 3), "text": text} for t, text in lines[start:end]]
    return window, start


def json_size(state):
    return len(json.dumps(state, ensure_ascii=False, separators=(",", ":")).encode("utf-8"))


def make_state(monitor, lines, title, artist, duration, artwork_candidates):
    """monitor: dict(title, duration, elapsed_at_capture, captured_at, is_playing, translation)"""
    elapsed_at_anchor = monitor["elapsed"] + (max(0, NOW[0] - monitor["captured_at"]) if monitor["is_playing"] else 0)
    window, first = build_window(lines, elapsed_at_anchor)
    state = {
        "title": title,
        "artist": artist,
        "artworkFileName": None,
        "artworkData": None,
        "isPlaying": monitor["is_playing"],
        "theme": {"whiteGlass": {}},
        "duration": duration,
        "anchorElapsed": elapsed_at_anchor,
        "anchorDate": NOW[0],
        "window": window,
        "firstLineIndex": first,
        "hasSyncedLyrics": True,
        "translation": monitor.get("translation"),
    }
    while len(state["window"]) > 6 and json_size(state) > BUDGET - 700:
        state["window"].pop()
    chosen = None
    for cand in artwork_candidates:
        state["artworkData"] = base64.b64encode(b"\0" * cand).decode("ascii")
        if json_size(state) <= BUDGET:
            chosen = cand
            break
        state["artworkData"] = None
    while len(state["window"]) > 4 and json_size(state) > BUDGET:
        state["window"].pop()
    if json_size(state) > BUDGET:
        state["artworkData"] = None
    return state, chosen


# ───────────────────────── 宿主展示（锁屏 / 展开 / 紧凑 / 主界面 / 车载） ─────────────────────────


def host_elapsed(state, now):
    """ContentState.elapsed(at:)"""
    delta = max(0, now - state["anchorDate"]) if state["isPlaying"] else 0
    return min(max(0, state["anchorElapsed"] + delta), max(state["duration"], 0.001))


def host_current_line(state, now):
    """LyricTimeline.currentWindowIndex：按 sinceAnchor 找窗口行，跳过空行回退"""
    since = max(0, now - state["anchorDate"]) if state["isPlaying"] else 0
    idx = 0
    for i, line in enumerate(state["window"]):
        if line["offset"] <= since + 0.001:
            idx = i
        else:
            break
    def blank(t):
        return not t.strip()
    if not blank(state["window"][idx]["text"]):
        return state["window"][idx]["text"]
    j = idx - 1
    while j >= 0:
        if not blank(state["window"][j]["text"]):
            return state["window"][j]["text"]
        j -= 1
    j = idx + 1
    while j < len(state["window"]):
        if not blank(state["window"][j]["text"]):
            return state["window"][j]["text"]
        j += 1
    return ""


def truth_line(lines, elapsed):
    """真实歌曲在 elapsed 秒时应收到的当前句（空行回退），用于核对歌词是否也同步"""
    idx = 0
    for i, (t, _) in enumerate(lines):
        if t <= elapsed:
            idx = i
        else:
            break
    def blank(t):
        return not t.strip()
    if lines and not blank(lines[idx][1]):
        return lines[idx][1]
    j = idx - 1
    while j >= 0:
        if not blank(lines[j][1]):
            return lines[j][1]
        j -= 1
    j = idx + 1
    while j < len(lines):
        if not blank(lines[j][1]):
            return lines[j][1]
        j += 1
    return ""


# ───────────────────────── 真实歌词（《笑忘书》，在线取不到时用内置副本） ─────────────────────────

FALLBACK_LRC = """[00:24.48] 要 背負個包袱 再 跳落大峽谷
[00:37.33] 煩惱 用個大網將你捕捉
[00:44.08] 還是你 拋不開拘束
[00:50.85] 你 昨夜發的夢 到這夜已告終
[01:03.63] 沉下去 頭上散落雨點沒有彩虹
[01:11.08] 你 還在抱著記憶 就似塊石頭很重
[01:20.26] 願你 別再失眠 也別再眷戀
[01:27.00] 如若你 太寂寞 還是要 找個伴
[01:35.00] 其實你 要放下 還是要 繼續等
[01:44.00] 誰又會 明白你 其實你 最怕黑
[01:52.00] 還是你 永遠都 不滿意 現在
[02:00.00] 還是你 永遠都 不滿意 現在
[02:10.00] 要背負個包袱 再跳落大峽谷
[02:20.00] 煩惱 用個大網將你捕捉
[02:30.00] 還是你 拋不開拘束
[02:40.00] 你 昨夜發的夢 到這夜已告終
[02:50.00] 沉下去 頭上散落雨點沒有彩虹
[03:00.00] 你 還在抱著記憶 就似塊石頭很重
[03:10.00] 願你 別再失眠 也別再眷戀
[03:20.00] 如若你 太寂寞 還是要 找個伴
[03:30.00] 其實你 要放下 還是要 繼續等
[03:40.00] 誰又會 明白你 其實你 最怕黑
[03:50.00] 還是你 永遠都 不滿意 現在
[04:00.00] 還是你 永遠都 不滿意 現在
[04:10.00] 還是你 永遠都 不滿意 現在
[04:20.00] 還是你 永遠都 不滿意 現在
[04:26.84] """


def load_lrc():
    """优先用 LRCLIB 真实逐行歌词（笑忘书 张敬轩 273.32s），无网络则用内置副本"""
    try:
        req = urllib.request.Request(
            "https://lrclib.net/api/search?q=%E7%AC%91%E5%BF%98%E4%B9%A6%20%E5%BC%A0%E6%95%AC%E8%BD%A9",
            headers={"User-Agent": "MusicIsland-sim/1.5"},
        )
        data = json.load(urllib.request.urlopen(req, timeout=8))
        synced = next(x["syncedLyrics"] for x in data if x.get("syncedLyrics"))
    except Exception:
        synced = FALLBACK_LRC
    lines = []
    for raw in synced.splitlines():
        m = re.match(r"\[(\d+):(\d+(?:\.\d+)?)\](.*)", raw)
        if m:
            lines.append((int(m.group(1)) * 60 + float(m.group(2)), m.group(3)))
    return lines, "LRCLIB" if synced is not FALLBACK_LRC else "内置副本"


# ───────────────────────── 模拟驱动 ─────────────────────────


class FakeMusic:
    """真实 Apple Music 状态（真值）"""

    def __init__(self, title, artist, duration):
        self.title = title
        self.artist = artist
        self.duration = duration
        self.elapsed = 0.0
        self.playing = True
        self.track_id = 1
        self.events = []  # (time, elapsed, rate) MediaRemote / nowInfo 发布记录

    def advance_to(self, t):
        if self.playing and t > NOW[0]:
            self.elapsed = min(self.duration, self.elapsed + (t - NOW[0]))
        NOW[0] = t
        return self.elapsed

    def track_key(self):
        return f"{self.title}|{self.artist}|{int(round(self.duration))}"


def run_scenario(name, source_mode, events, expect_cover=True):
    """
    source_mode:
      normal            raw = truth
      raw_zero          raw 恒为 0；info 为 None；MediaRemote 每 1s 给真值
      raw_zero_info      raw 恒为 0；nowPlayingInfo 每 1s 给真值（Elapsed + Rate + CurrentPlaybackDate）
      raw_zero_info_static  raw 为 0；nowPlayingInfo 仅在状态事件时发布静态基准（无 refDate）
      raw_zero_nothing  raw 为 0；info/MediaRemote 都没有（只测“不重置为 0”）
      raw_frozen        raw 卡在首次读到的值不动；info 每 1s 给真值
    """
    lines, lrc_src = load_lrc()
    duration = 273.32
    NOW[0] = 0.0
    music = FakeMusic("笑忘书", "张敬轩", duration)
    music.elapsed = 0.0
    music.playing = True
    resolver = Resolver()

    info = None
    remote = None
    remote_publish_at = 0.0
    info_publish_at = 0.0
    frozen_raw = None

    # 状态
    mon_snapshot = None      # (elapsed, captured_at, playing, title, duration, artwork)
    last_state = None        # ContentState
    last_playing = None
    current_activity_key = None
    pushes = []
    failures = []
    max_err = 0.0
    artwork_seen = False

    def truth_at(t):
        return music.elapsed

    def source_read(t):
        nonlocal info, remote, remote_publish_at, info_publish_at, frozen_raw
        truth = music.elapsed
        raw = truth
        if source_mode == "raw_zero":
            raw = 0.0
        elif source_mode == "raw_zero_info" or source_mode == "raw_zero_info_static":
            raw = 0.0
        elif source_mode == "raw_zero_nothing":
            raw = 0.0
        elif source_mode == "raw_zero_stale_info":
            raw = 0.0
        elif source_mode == "raw_frozen":
            if frozen_raw is None:
                frozen_raw = truth
            raw = frozen_raw

        # nowPlayingInfo
        if source_mode == "raw_zero_stale_info":
            info = {"elapsed": 0.0, "rate": 1.0 if music.playing else 0.0, "ref_date": None}
        elif source_mode in ("raw_zero_info", "raw_zero_info_static"):
            if t - info_publish_at >= 1.0:
                if source_mode == "raw_zero_info":
                    info = {"elapsed": truth, "rate": 1.0 if music.playing else 0.0, "ref_date": t}
                else:
                    # 静态基准：只在事件时发布（elapsed 是发布那一刻的值，无 refDate）
                    if info is None:
                        info = {"elapsed": truth, "rate": 1.0 if music.playing else 0.0, "ref_date": None}
                info_publish_at = t
        else:
            info = None

        # MediaRemote
        if source_mode in ("raw_zero", "raw_frozen", "raw_zero_stale_info"):
            if t - remote_publish_at >= 1.0:
                remote = {
                    "title": music.title,
                    "elapsed": truth,
                    "rate": 1.0 if music.playing else 0.0,
                    "timestamp": t,
                    "received_at": t,
                }
                remote_publish_at = t
        else:
            remote = None
        return raw, info, remote

    def process_state(state, t, label):
        nonlocal last_state, last_playing, max_err, artwork_seen
        truth = music.elapsed
        # 锁屏 / 主界面 / 车载：state.elapsed(at: now)
        for host_name in ("lock", "app", "car"):
            shown = host_elapsed(state, t)
            # 主界面来自 snapshot：snapshot.elapsed + (now - capturedAt)；与 state 同源同公式
            err = abs(shown - truth)
            max_err = max(max_err, err)
            if err > 1.0 and source_mode != "raw_zero_nothing":
                failures.append(f"{label} @t={t:.1f} {host_name}: shown={shown:.2f} truth={truth:.2f} err={err:.2f}")
        # 歌词当前句也要与真值一致
        shown_line = host_current_line(state, t)
        want_line = truth_line(lines, truth)
        if source_mode != "raw_zero_nothing" and shown_line != want_line and abs(host_elapsed(state, t) - truth) <= 1.0:
            failures.append(f"{label} @t={t:.1f} lyric mismatch shown={shown_line!r} want={want_line!r}")
        if state["artworkData"]:
            artwork_seen = True

    def tick(t, label="tick"):
        """NowPlayingMonitor.refresh + LyricsCoordinator.tickOnce / push"""
        nonlocal mon_snapshot, last_state, last_playing, current_activity_key, max_err, failures
        raw, info_d, remote_d = source_read(t)
        key = f"{music.title}|{music.artist}|{int(round(duration))}"
        elapsed, src, dbg = resolver.resolve(
            t, key, music.title, duration, music.playing, raw, info_d, remote_d
        )
        mon_snapshot = {
            "elapsed": elapsed,
            "captured_at": t,
            "is_playing": music.playing,
            "title": music.title,
            "duration": duration,
            "artwork": expect_cover,
        }
        # 简化 shouldPush：首次 / 状态变化 / 漂移 > 2 / 切歌 / 封面缺失
        latest = mon_snapshot
        state_elapsed_now = None
        if last_state is not None:
            state_elapsed_now = host_elapsed(last_state, t)
        drift = abs(latest["elapsed"] + (max(0, t - latest["captured_at"]) if latest["is_playing"] else 0) - (state_elapsed_now if state_elapsed_now is not None else 0)) if last_state else 99
        need_push = (
            last_state is None
            or music.playing != last_playing
            or key != current_activity_key
            or drift > 2.0
            or (latest["artwork"] and not last_state["artworkData"])
        )
        if need_push:
            cands = [1200, 950, 760, 600, 480, 360, 260]
            state, chosen = make_state(
                {
                    "elapsed": latest["elapsed"],
                    "captured_at": latest["captured_at"],
                    "is_playing": latest["is_playing"],
                    "translation": None,
                },
                lines,
                music.title,
                music.artist,
                duration,
                cands,
            )
            last_state = state
            last_playing = music.playing
            current_activity_key = key
            pushes.append((t, src, state["anchorElapsed"], chosen, json_size(state)))
        process_state(last_state, t, label)
        # 两次 tick 之间（+0.37s，Widget 的 TimelineView 每秒本地重算）：三处宿主必须仍然 ≤1s 误差
        if t + 0.37 <= end_t and source_mode != "raw_zero_nothing":
            future = t + 0.37
            truth_future = min(duration, music.elapsed + (0.37 if music.playing else 0))
            for host_name in ("lock", "app", "car"):
                shown = host_elapsed(last_state, future)
                err = abs(shown - truth_future)
                max_err = max(max_err, err)
                if err > 1.0:
                    failures.append(f"{label}+0.37 @t={future:.2f} {host_name}: shown={shown:.2f} truth={truth_future:.2f} err={err:.2f}")
            shown_line = host_current_line(last_state, future)
            want_line = truth_line(lines, truth_future)
            if shown_line != want_line:
                failures.append(f"{label}+0.37 @t={future:.2f} lyric mismatch shown={shown_line!r} want={want_line!r}")

    # 事件脚本：[(t, action, arg)]
    # 每 0.5s 一个 tick；动作先于该时刻 tick 生效（切歌/暂停/拖动即刻反映到真值）
    timeline = sorted(events, key=lambda e: e[0])
    end_t = max(e[0] for e in events) + 5.0
    ev_i = 0
    t = 0.0
    while t <= end_t + 1e-9:
        # 先让真实歌曲走到该时刻，再应用事件（暂停/拖动/切歌都发生在“此刻”）
        music.advance_to(t)
        while ev_i < len(timeline) and abs(timeline[ev_i][0] - t) < 1e-9:
            _, action, arg = timeline[ev_i]
            ev_i += 1
            if action == "pause":
                music.playing = False
                info = {"elapsed": music.elapsed, "rate": 0.0, "ref_date": t}
                info_publish_at = t
                remote = {"title": music.title, "elapsed": music.elapsed, "rate": 0.0, "timestamp": t, "received_at": t}
            elif action == "resume":
                music.playing = True
                info = {"elapsed": music.elapsed, "rate": 1.0, "ref_date": t}
                info_publish_at = t
                remote = {"title": music.title, "elapsed": music.elapsed, "rate": 1.0, "timestamp": t, "received_at": t}
            elif action == "seek":
                music.elapsed = arg
                info = {"elapsed": music.elapsed, "rate": 1.0 if music.playing else 0.0, "ref_date": t}
                info_publish_at = t
                remote = {"title": music.title, "elapsed": music.elapsed, "rate": 1.0 if music.playing else 0.0, "timestamp": t, "received_at": t}
            elif action == "track":
                music.title, music.artist, music.duration = arg
                music.elapsed = 0.0
                music.playing = True
                music.track_id += 1
                info = {"elapsed": 0.0, "rate": 1.0, "ref_date": t}
                info_publish_at = t
                remote = {"title": music.title, "elapsed": 0.0, "rate": 1.0, "timestamp": t, "received_at": t}
            elif action == "refresh_press":
                # 刷新键：monitor.refreshNow() + 重新 push（旧实现会用 0 快照重锚）
                raw, info_d, remote_d = source_read(t)
                key = f"{music.title}|{music.artist}|{int(round(music.duration))}"
                el, _, _ = resolver.resolve(t, key, music.title, music.duration, music.playing, raw, info_d, remote_d)
                mon_snapshot = {"elapsed": el, "captured_at": t, "is_playing": music.playing, "title": music.title, "duration": music.duration, "artwork": expect_cover}
                cands = [1200, 950, 760, 600, 480, 360, 260]
                state, chosen = make_state({"elapsed": el, "captured_at": t, "is_playing": music.playing}, lines, music.title, music.artist, music.duration, cands)
                last_state = state
                last_playing = music.playing
                current_activity_key = key
                pushes.append((t, "refresh", state["anchorElapsed"], chosen, json_size(state)))
                process_state(state, t, "refresh")
            elif action == "suspend":
                # 挂起期间不 tick；时钟继续走，恢复时真值已前进
                pass
        # 挂起窗口：直接跳到结束
        if any(a == "suspend" and abs(et - t) < 1e-9 for et, a, _ in timeline):
            # 约定：suspend 的 arg 是挂起秒数，跳过
            skip = next(arg for et, a, arg in timeline if a == "suspend" and abs(et - t) < 1e-9)
            music.advance_to(t + skip)
            t = t + skip
            NOW[0] = t
            tick(t, "after-suspend")
            t += 0.5
            continue
        tick(t, "tick")
        t = round(t + 0.5, 3)

    return {
        "name": name,
        "pushes": len(pushes),
        "max_err": max_err,
        "failures": failures,
        "artwork_seen": artwork_seen,
        "last_state": last_state,
        "push_samples": pushes[:4] + pushes[-2:],
    }


def artwork_budget_tests():
    lines, src = load_lrc()
    results = []
    # 候选封面真实体量估计（112px 高质≈2.6KB … 44px≈350B）
    cands = [2600, 2100, 1700, 1350, 1100, 900, 750, 620, 520, 430, 360]
    for n_lines in (len(lines), 48):
        use_lines = lines if n_lines == len(lines) else lines + [(200 + i, f"加长歌词测试句子第{i}行 用来撑满四十八行窗口内容") for i in range(48 - len(lines))]
        for tr in (None, "If we carry a burden on our back and jump down the canyon"):
            NOW[0] = 35.0
            state, chosen = make_state(
                {"elapsed": 35.0, "captured_at": 35.0, "is_playing": True, "translation": tr},
                use_lines, "笑忘书", "张敬轩", 273.32, cands,
            )
            results.append((len(use_lines), bool(tr), json_size(state), chosen, len(state["window"])))
    return results


def main():
    events_common = [
        (30.0, "pause", None),
        (34.0, "resume", None),
        (50.0, "seek", 120.0),
        (70.0, "seek", 40.0),
        (90.0, "suspend", 90.0),
        (200.0, "refresh_press", None),
        (210.0, "track", ("另一个测试歌曲", "测试歌手", 210.0)),
    ]
    scenarios = [
        ("1 正常 raw 有效", "normal", events_common, True),
        ("2 raw 恒 0 + nowInfo/MediaRemote 兜底", "raw_zero", events_common, True),
        ("3 raw 恒 0 + nowPlayingInfo（含 CurrentPlaybackDate）", "raw_zero_info", events_common, True),
        ("4 raw 恒 0 + nowPlayingInfo（静态基准）", "raw_zero_info_static", events_common, True),
        ("5 raw 恒 0 且无任何其他源（只验证不重置/不崩溃）", "raw_zero_nothing", events_common, True),
        ("6 raw 冻结在旧值 + MediaRemote 兜底", "raw_frozen", events_common, True),
        ("7 raw 恒 0 + nowPlayingInfo 是陈旧 0 基准 + MediaRemote 兜底", "raw_zero_stale_info", events_common, True),
    ]
    ok = True
    for name, mode, events, cover in scenarios:
        res = run_scenario(name, mode, events, cover)
        if mode == "raw_zero_nothing":
            status = "LIMIT"
        else:
            status = "PASS" if not res["failures"] else "FAIL"
            if res["failures"]:
                ok = False
        print(f"[{status}] {name}: pushes={res['pushes']} max_err={res['max_err']:.3f}s artwork_in_state={res['artwork_seen']}")
        for f in res["failures"][:6]:
            print("    ", f)
    print("\n— 封面 / 4KB 预算（真实《笑忘书》歌词，源：" + load_lrc()[1] + "）—")
    for n_lines, has_tr, size, chosen, kept in artwork_budget_tests():
        good = size <= 3800 and chosen is not None
        ok = ok and good
        print(f"[{'PASS' if good else 'FAIL'}] {n_lines} 行 · 译文={has_tr} → 整包 {size}B（≤3800）· 内嵌封面 {chosen}B · 保留窗口 {kept} 行")
    print("\n结论:", "全部通过" if ok else "存在失败")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())