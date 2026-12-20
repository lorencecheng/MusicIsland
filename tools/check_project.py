#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
MusicIsland 工程静态自检脚本。

校验项：
  (a) project.pbxproj 括号 / 花括号配平（忽略字符串字面量内部）
  (b) 每个 PBXFileReference 的路径在磁盘上存在（BUILT_PRODUCTS_DIR 产物除外）
  (c) 两个 target 的 Sources 文件数：App = 17（13 App + 4 Shared），Widget = 12（8 Widget + 4 Shared）
  (d) 两份 entitlements 里的 App Group 与 Shared/IslandTheme.swift 的默认 group 一致
  (e) 依赖方向：App 依赖 Widget，Widget 不依赖 App
  (f) CI 工作流 build.yml 存在且包含关键出包步骤；有 PyYAML 时校验 YAML 语法
  (g) 共享 scheme 存在，BuildableReference 指向 App target 且产物为 .app
  (h) 风格截图与渲染脚本存在（并行产出中缺失记 WARN，不记 FAIL）

说明：业务 .swift 由其他岗位并行写入，缺失时以 WARN 列出，不作为致命错误；
语法错误、配置项缺失、引用断裂、App Group 不一致记为 FAIL。
"""

import json
import os
import re
import sys
import plistlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PBXPROJ = os.path.join(ROOT, "MusicIsland.xcodeproj", "project.pbxproj")

APP_SWIFT = [
    "MusicIslandApp.swift", "RootView.swift", "NowPlayingMonitor.swift",
    "LyricsProvider.swift", "LRCLIBClient.swift", "LRCParser.swift",
    "LyricsCoordinator.swift", "LiveActivityController.swift",
    "BackgroundKeepAlive.swift", "ArtworkStore.swift", "SettingsView.swift",
    "ThemeGalleryView.swift", "CarModeView.swift",
]
WIDGET_SWIFT = [
    "LyricsLiveActivityBundle.swift", "LyricsLiveActivity.swift", "LyricTimeline.swift",
    "MarqueeText.swift", "ThemeStyles.swift", "IslandExpandedView.swift",
    "IslandCompactViews.swift", "LockScreenLyricsView.swift",
]
SHARED_SWIFT = ["LyricModels.swift", "LyricsActivityAttributes.swift", "IslandTheme.swift", "LiveActivityIntents.swift"]

EXPECTED_SOURCES = {"MusicIsland": len(APP_SWIFT) + len(SHARED_SWIFT),
                    "MusicIslandLiveActivity": len(WIDGET_SWIFT) + len(SHARED_SWIFT)}

failures = []
warnings = []
passes = []


def ok(msg):
    passes.append(msg)


def fail(msg):
    failures.append(msg)


def warn(msg):
    warnings.append(msg)


def strip_comments(text):
    """去掉 // 行注释与 /* */ 块注释，保留字符串字面量内容。"""
    out = []
    i, n = 0, len(text)
    in_str = False
    while i < n:
        ch = text[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == '"':
                in_str = False
            i += 1
            continue
        if ch == '"':
            in_str = True
            out.append(ch)
            i += 1
        elif ch == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                i += 1
        elif ch == "/" and i + 1 < n and text[i + 1] == "*":
            i += 2
            while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                i += 1
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def check_balance(text):
    pairs = {")": "(", "}": "{", "]": "["}
    stack = []
    in_str = False
    esc = False
    for ch in text:
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == '"':
                in_str = False
            continue
        if ch == '"':
            in_str = True
        elif ch in "({[":
            stack.append(ch)
        elif ch in ")}]":
            if not stack or stack.pop() != pairs[ch]:
                return False, "括号不配平：遇到 %s" % ch
    if in_str:
        return False, "字符串未闭合"
    if stack:
        return False, "存在未闭合括号，剩余 %d 个" % len(stack)
    return True, "括号 / 花括号配平"


HEX24 = re.compile(r"\b[0-9a-f]{24}\b")


def parse_objects(clean):
    """按花括号配平切出每个对象，返回 {id: block_text}。

    只识别「ID = {」形式的定义处；ID 在引用处（`key = ID;` 或列表中）出现时跳过，
    避免把后续对象的块误并入当前对象。
    """
    objects = {}
    pos = 0
    def_re = re.compile(r"([0-9a-f]{24})\s*=\s*\{")
    while True:
        m = def_re.search(clean, pos)
        if not m:
            break
        oid = m.group(1)
        brace = clean.find("{", m.end() - 1)
        depth = 0
        i = brace
        in_str = False
        esc = False
        while i < len(clean):
            ch = clean[i]
            if in_str:
                if esc:
                    esc = False
                elif ch == "\\":
                    esc = True
                elif ch == '"':
                    in_str = False
            elif ch == '"':
                in_str = True
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        objects[oid] = clean[brace + 1:i]
        pos = i + 1
    return objects


def field(block, key):
    m = re.search(r"%s\s*=\s*([^;]+);" % re.escape(key), block)
    return m.group(1).strip() if m else None


def id_list(block, key):
    m = re.search(r"%s\s*=\s*\((.*?)\);" % re.escape(key), block, re.S)
    if not m:
        return []
    return HEX24.findall(m.group(1))


def main():
    if not os.path.exists(PBXPROJ):
        fail("找不到 project.pbxproj：%s" % PBXPROJ)
        return report()

    raw = open(PBXPROJ, encoding="utf-8").read()

    # (a) 配平
    balanced, msg = check_balance(raw)
    (ok if balanced else fail)("(a) %s" % msg)

    clean = strip_comments(raw)
    objects = parse_objects(clean)

    isa_of = {}
    for oid, block in objects.items():
        isa = field(block, "isa")
        if isa:
            isa_of[oid] = isa

    # 分类归集
    file_refs = {}   # fr -> block
    groups = {}      # gid -> block
    targets = {}     # tid -> block
    build_files = {} # bf -> block
    phases = {}
    proxies = {}
    deps = {}
    configs = {}

    for oid, block in objects.items():
        isa = isa_of.get(oid)
        if isa == "PBXFileReference":
            file_refs[oid] = block
        elif isa == "PBXGroup":
            groups[oid] = block
        elif isa == "PBXNativeTarget":
            targets[oid] = block
        elif isa == "PBXBuildFile":
            build_files[oid] = block
        elif isa in ("PBXSourcesBuildPhase", "PBXFrameworksBuildPhase",
                     "PBXResourcesBuildPhase", "PBXCopyFilesBuildPhase"):
            phases[oid] = block
        elif isa == "PBXContainerItemProxy":
            proxies[oid] = block
        elif isa == "PBXTargetDependency":
            deps[oid] = block
        elif isa == "XCBuildConfiguration":
            configs[oid] = block

    # 引用完整性：build file 的 fileRef 必须存在
    for bf, block in build_files.items():
        ref = field(block, "fileRef")
        if ref and ref not in file_refs and ref not in [
                field(b, "productReference") for b in targets.values()]:
            fail("引用断裂：构建文件 %s 指向不存在的 fileRef %s" % (bf, ref))

    # fr -> 所属 group
    fr_group = {}
    for gid, block in groups.items():
        for child in id_list(block, "children"):
            fr_group[child] = gid

    # (b) 磁盘存在性
    missing = []
    for fr, block in file_refs.items():
        path = field(block, "path")
        tree = field(block, "sourceTree")
        if path is None:
            fail("文件引用 %s 缺少 path" % fr)
            continue
        path = path.strip('"')
        if tree and tree.strip('"') == "BUILT_PRODUCTS_DIR":
            continue  # 编译产物，不检查磁盘
        gid = fr_group.get(fr)
        group_path = ""
        if gid:
            gp = field(groups[gid], "path")
            group_path = gp.strip('"') if gp and gp.strip('"') != '""' else ""
        rel = os.path.join(group_path, path) if group_path else path
        if not os.path.exists(os.path.join(ROOT, rel)):
            missing.append(rel)
    if missing:
        for rel in sorted(missing):
            warn("文件缺失（其他岗位并行写入中）：%s" % rel)
    else:
        ok("(b) 所有 PBXFileReference 路径均在磁盘存在")

    # (c) Sources 文件数
    target_name = {}
    target_phase = {}
    for tid, block in targets.items():
        target_name[tid] = field(block, "name")
        for ph in id_list(block, "buildPhases"):
            if isa_of.get(ph) == "PBXSourcesBuildPhase":
                target_phase[tid] = ph

    sources_ok = True
    for tid, name in target_name.items():
        ph = target_phase.get(tid)
        if not ph:
            fail("target %s 缺少 Sources Build Phase" % name)
            continue
        bfs = id_list(phases[ph], "files")
        expected = EXPECTED_SOURCES.get(name)
        if len(bfs) == expected:
            ok("(c) target %s Sources 文件数 = %d（期望 %d）" % (name, len(bfs), expected))
        else:
            sources_ok = False
            fail("(c) target %s Sources 文件数 = %d，期望 %d" % (name, len(bfs), expected))

    # Shared 三件套必须同时在两个 target 的 Sources 里
    shared_frs = {}
    for sf in SHARED_SWIFT:
        for fr, block in file_refs.items():
            if field(block, "path") == '"%s"' % sf or field(block, "path") == sf:
                shared_frs[sf] = fr
    for tid, name in target_name.items():
        ph = target_phase[tid]
        bfs = id_list(phases[ph], "files")
        refs = {field(build_files[bf], "fileRef") for bf in bfs}
        for sf, fr in shared_frs.items():
            if fr not in refs:
                fail("Shared 文件 %s 未编入 target %s" % (sf, name))

    # (e) 依赖方向：App 依赖 Widget，Widget 不依赖 App
    app_tid = next((t for t, n in target_name.items() if n == "MusicIsland"), None)
    widget_tid = next((t for t, n in target_name.items() if n == "MusicIslandLiveActivity"), None)
    if app_tid and widget_tid:
        app_deps = id_list(targets[app_tid], "dependencies")
        widget_deps = id_list(targets[widget_tid], "dependencies")
        if not app_deps:
            fail("(e) App target 缺少对 Widget target 的 PBXTargetDependency")
        if widget_deps:
            fail("(e) Widget target 不应持有 dependencies，当前为 %s" % widget_deps)
        dep_ok = True
        for dep_id in app_deps:
            dep_block = deps.get(dep_id)
            if not dep_block:
                fail("(e) 找不到 dependency 对象 %s" % dep_id)
                dep_ok = False
                continue
            proxy_id = field(dep_block, "proxy")
            dep_target = field(dep_block, "target")
            proxy_block = proxies.get(proxy_id)
            if not proxy_block:
                fail("(e) dependency %s 缺少可用 proxy" % dep_id)
                dep_ok = False
                continue
            remote = field(proxy_block, "remoteGlobalIDString")
            if remote != widget_tid:
                fail("(e) proxy remoteGlobalIDString = %s，未指向 Widget target %s" % (remote, widget_tid))
                dep_ok = False
            if dep_target != widget_tid:
                fail("(e) dependency target = %s，未指向 Widget target %s" % (dep_target, widget_tid))
                dep_ok = False
        if app_deps and dep_ok and not widget_deps:
            ok("(e) App target 依赖 Widget target（dependencies 非空，proxy 指向 MusicIslandLiveActivity）")
            ok("(e) Widget target dependencies 为空")

    # (d) App Group 一致性
    theme_path = os.path.join(ROOT, "Shared", "IslandTheme.swift")
    theme_group = None
    if os.path.exists(theme_path):
        theme_text = open(theme_path, encoding="utf-8").read()
        # v1.2：appGroupID 是运行时解析的闭包，真值在 defaultAppGroupID；
        # 先兼容老写法 appGroupID = "..."，匹配不到再读 defaultAppGroupID。
        m = re.search(r'(?<!default)appGroupID\s*=\s*"([^"]+)"', theme_text)
        if not m:
            m = re.search(r'defaultAppGroupID\s*=\s*"([^"]+)"', theme_text)
        if m:
            theme_group = m.group(1)
        else:
            fail("IslandTheme.swift 中未找到 appGroupID / defaultAppGroupID 定义")
    else:
        fail("缺少 Shared/IslandTheme.swift")

    entitlements = [
        os.path.join(ROOT, "MusicIsland", "MusicIsland.entitlements"),
        os.path.join(ROOT, "MusicIslandLiveActivity", "MusicIslandLiveActivity.entitlements"),
    ]
    ent_groups = []
    for ep in entitlements:
        if not os.path.exists(ep):
            fail("缺少 entitlements：%s" % os.path.relpath(ep, ROOT))
            continue
        data = plistlib.load(open(ep, "rb"))
        groups = data.get("com.apple.security.application-groups", [])
        if not groups:
            fail("%s 未声明 application-groups" % os.path.relpath(ep, ROOT))
        ent_groups.append((os.path.relpath(ep, ROOT), groups[0] if groups else None))

    if theme_group:
        for rel, g in ent_groups:
            if g == theme_group:
                ok("(d) %s App Group = %s，与 IslandTheme.swift 一致" % (rel, g))
            else:
                fail("(d) %s App Group = %s，与 IslandTheme.swift 的 %s 不一致" % (rel, g, theme_group))

    # 关键 build settings 抽查
    bundle_ids = {}
    for cid, block in configs.items():
        bid = field(block, "PRODUCT_BUNDLE_IDENTIFIER")
        name = field(block, "name")
        if bid:
            bundle_ids.setdefault(bid.strip('"'), set()).add(name)
    for expected_bid, tgt in [("com.lorence.musicisland", "MusicIsland"),
                              ("com.lorence.musicisland.LiveActivity", "Widget")]:
        if expected_bid in bundle_ids:
            ok("Bundle ID %s（%s）已配置" % (expected_bid, tgt))
        else:
            fail("缺少 Bundle ID：%s" % expected_bid)

    # 部署目标 / Swift 版本抽查
    for cid, block in configs.items():
        dep = field(block, "IPHONEOS_DEPLOYMENT_TARGET")
        swift = field(block, "SWIFT_VERSION")
        if dep and dep.strip('"') != "17.0":
            fail("部署目标不是 17.0：%s" % dep)
        if swift and swift.strip('"') != "5.0":
            fail("Swift 版本不是 5.0：%s" % swift)
    ok("部署目标 iOS 17.0 / Swift 5.0 已抽查")

    # (f) CI 工作流
    workflow_path = os.path.join(ROOT, ".github", "workflows", "build.yml")
    if not os.path.exists(workflow_path):
        fail("(f) 缺少 CI 工作流：.github/workflows/build.yml")
    else:
        wf_text = open(workflow_path, encoding="utf-8").read()
        wf_required = ["xcodebuild archive", "-scheme MusicIsland",
                       "CODE_SIGNING_ALLOWED=NO", "Payload", "upload-artifact"]
        missing_wf = [k for k in wf_required if k not in wf_text]
        if missing_wf:
            fail("(f) 工作流缺少关键步骤：%s" % ", ".join(missing_wf))
        else:
            ok("(f) 工作流包含 archive / scheme / 未签名 / Payload / 构件上传关键步骤")
        try:
            import yaml  # noqa: WPS433
            yaml.safe_load(wf_text)
            ok("(f) build.yml YAML 语法校验通过")
        except ImportError:
            warn("(f) 环境缺少 PyYAML，未校验 build.yml YAML 语法")
        except yaml.YAMLError as exc:
            fail("(f) build.yml YAML 语法错误：%s" % exc)

    # (g) 共享 scheme
    scheme_path = os.path.join(ROOT, "MusicIsland.xcodeproj", "xcshareddata",
                               "xcschemes", "MusicIsland.xcscheme")
    if not os.path.exists(scheme_path):
        fail("(g) 缺少共享 scheme：MusicIsland.xcscheme")
    else:
        scheme_text = open(scheme_path, encoding="utf-8").read()
        if 'BlueprintIdentifier = "ba5661210630377b8acfaeec"' not in scheme_text:
            fail("(g) scheme 的 BuildableReference 未指向 App target ba5661210630377b8acfaeec")
        buildable = re.search(r'BuildableName = "([^"]+)"', scheme_text)
        if not buildable or not buildable.group(1).endswith(".app"):
            fail("(g) scheme BuildableName 不是 .app 产物：%s" %
                 buildable.group(1) if buildable else "缺失")
        else:
            ok("(g) 共享 scheme 指向 App target，产物 %s" % buildable.group(1))

    # (h) 两套风格截图与渲染脚本（v1.3：felt / mono 已下线）
    screenshots_dir = os.path.join(ROOT, "docs", "screenshots")
    preview_script = os.path.join(ROOT, "tools", "render_style_previews.py")
    expected_shots = ["style-01-white-glass.png"]
    retired_shots = ["styles-compare.png", "style-01-cine.png", "style-02-glass.png", "style-03-felt.png", "style-04-mono.png"]
    skip_shots = "--skip-shots" in sys.argv
    if skip_shots:
        # GitHub 文本推送通道无法携带二进制 PNG：CI 里只校验代码/骨架/文本源，截图随发布 zip 交付。
        ok("(h) --skip-shots：跳过 PNG 产物校验（CI 文本仓库不带二进制截图），渲染脚本与文本源仍校验")
    elif not os.path.isdir(screenshots_dir):
        fail("(h) 缺少 docs/screenshots/ 目录")
    else:
        existing = set(os.listdir(screenshots_dir))
        missing = [n for n in expected_shots if n not in existing or os.path.getsize(os.path.join(screenshots_dir, n)) == 0]
        leftover = [n for n in retired_shots if n in existing]
        if missing:
            fail("(h) 缺少或为空的截图：%s" % ", ".join("docs/screenshots/" + n for n in missing))
        if leftover:
            fail("(h) 已下线风格的旧截图仍在：%s" % ", ".join(leftover))
        extra_shots = [f for f in existing if re.fullmatch(r"style-0\d.*\.png", f) and f not in expected_shots]
        if extra_shots:
            fail("(h) 出现计划外截图：%s" % ", ".join(sorted(extra_shots)))
        if not missing and not leftover and not extra_shots:
            ok("(h) 单主题「苹果白色玻璃」截图齐备（1 张），无已下线风格残留")
        report_path = os.path.join(screenshots_dir, "render-report.json")
        if os.path.exists(report_path):
            try:
                rr = json.load(open(report_path, encoding="utf-8"))
                imgs = [os.path.basename(x.get("path", "")) for x in rr.get("images", [])]
                if sorted(imgs) == sorted(expected_shots):
                    ok("(h) render-report.json 记录的 PNG 与交付一致")
                else:
                    fail("(h) render-report.json 的 PNG 清单不符：%s" % imgs)
            except Exception as exc:
                fail("(h) render-report.json 解析失败：%s" % exc)
        else:
            fail("(h) 缺少 docs/screenshots/render-report.json")
    if not os.path.exists(preview_script):
        fail("(h) 缺少 tools/render_style_previews.py")
    else:
        ok("(h) 风格截图渲染脚本存在")

    # (i) 单主题契约与残留扫描（v1.4：只保留 whiteGlass「苹果白色玻璃」）
    theme_path = os.path.join(ROOT, "Shared", "IslandTheme.swift")
    if os.path.exists(theme_path):
        t = open(theme_path, encoding="utf-8").read()
        cases = re.findall(r"^\s*case\s+(\w+)\s*(?://.*)?$", t, re.M)
        if cases == ["whiteGlass"]:
            ok("(i) IslandTheme 枚举仅 whiteGlass 唯一主题")
        else:
            fail("(i) IslandTheme 枚举 case 异常：%s" % cases)
        if "static let fallback: IslandTheme = .whiteGlass" in t and "init(from decoder: Decoder)" in t and "init(stored:" in t:
            ok("(i) 旧主题值安全回退：fallback=.whiteGlass + 宽容 Decodable + stored 构造齐备")
        else:
            fail("(i) 缺少旧主题值安全回退（fallback / init(from:) / init(stored:)）")
    # 唯一主题在共享层必须是 whiteGlass 的蓝色强调 #0071EC
    if "(red: 0.000, green: 0.443, blue: 0.925)" in open(theme_path, encoding="utf-8").read():
        ok("(i) 白玻璃强调色 #0071EC 已写入 Shared/IslandTheme.swift")
    else:
        fail("(i) Shared/IslandTheme.swift 缺少白玻璃强调色 #0071EC")
    # Swift 源码残留扫描（允许注释里写历史说明，不允许代码符号残留）
    residue_hits = []
    for dp, dn, fn in os.walk(ROOT):
        dn[:] = [d for d in dn if d not in {".git", "__pycache__"}]
        for f in fn:
            if not f.endswith(".swift"):
                continue
            fp = os.path.join(dp, f)
            for ln, line in enumerate(open(fp, encoding="utf-8"), 1):
                code = line.split("//", 1)[0]
                if re.search(r"\.(felt|mono|cine|glass)\b|MonoLeadingBar|monoProgress|feltDecorations|monoDecorations|cineDecorations|glassDecorations|SeededRandom|stitchBorder", code):
                    residue_hits.append("%s:%d" % (os.path.relpath(fp, ROOT), ln))
    if residue_hits:
        fail("(i) Swift 源码仍有已下线风格残留：%s" % ", ".join(residue_hits[:8]))
    else:
        ok("(i) Swift 源码无 felt / mono / cine / glass 代码残留")
    preview_html = os.path.join(screenshots_dir, "preview.html")
    if os.path.exists(preview_html):
        h = open(preview_html, encoding="utf-8").read()
        themes = re.findall(r'data-theme="([A-Za-z]+)"', h)
        if sorted(set(themes)) == ["whiteGlass"]:
            ok("(i) preview.html 仅含 whiteGlass 唯一主题块")
        else:
            fail("(i) preview.html 主题块异常：%s" % sorted(set(themes)))
        if re.search(r'data-theme="(cine|glass)"|style-0[23]-(cine|glass)|styles-compare', h):
            fail("(i) preview.html 仍有 cine / glass 旧主题引用")
    else:
        fail("(i) 缺少 docs/screenshots/preview.html")

    return report()


def report():
    print("=" * 64)
    print("MusicIsland 工程自检报告")
    print("工程根目录：%s" % ROOT)
    print("=" * 64)
    for m in passes:
        print("  [PASS] %s" % m)
    for m in warnings:
        print("  [WARN] %s" % m)
    for m in failures:
        print("  [FAIL] %s" % m)
    print("-" * 64)
    print("汇总：PASS %d / WARN %d / FAIL %d" % (len(passes), len(warnings), len(failures)))
    if failures:
        print("结论：存在硬性问题，需整改。")
        return 1
    print("结论：静态自检通过（WARN 为并行写入中的缺失文件，不影响工程结构）。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
