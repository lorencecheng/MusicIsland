//
//  RootView.swift
//  MusicIsland · 主 App（v1.4 · 苹果白色玻璃）
//
//  布局（自上而下，全部在 L0 内容层，直接落在浅色光晕底上，不糊玻璃）：
//  1. 原生 Large Title「灵动岛歌词」+ 实时活动状态行
//  2. 正在播放：封面 96pt / 歌名 / 歌手 / 3pt 进度条 + 双时间码
//  3. 歌词：无卡片、无描边，当前句 29pt 加粗墨色，相邻句逐级变淡
//  4. 不透明白卡：外观「苹果白色玻璃」信息行 + 设置入口（不是玻璃，只是内容分组）
//  唯一常驻玻璃：底部浮动胶囊栏（ultraThinMaterial + 白渐变 + 1pt 高光描边），内含强调蓝主按钮。
//  颜色取自设计稿：墨 #0B0D12、次字 #5F6B7A、强调 #0071EC、底 #F2F4F8 → #E7ECF4。
//

import SwiftUI
import UIKit
import Translation

/// 主 App 内部复用的白玻璃色板（与设计稿的对比度实测一致）。
enum AppPalette {
    /// 墨色主字 #0B0D12（on #F2F4F8 = 17.6:1）
    static let ink = Color(red: 0.043, green: 0.051, blue: 0.071)
    /// 深一档的次字 #3A4351
    static let ink2 = Color(red: 0.227, green: 0.263, blue: 0.318)
    /// 次字 #5F6B7A（on #F2F4F8 = 4.93:1）
    static let secondary = Color(red: 0.373, green: 0.420, blue: 0.478)
    /// 强调蓝 #0071EC（白字压其上 4.59:1）
    static let accent = Color(red: 0.000, green: 0.443, blue: 0.925)
}

/// 浅色光晕底：左上角从专辑封面借来的暖光 + 右下角系统冷光 + 竖向白→雾蓝渐变。
struct WhiteGlassBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.984, green: 0.988, blue: 0.997),
                    Color(red: 0.945, green: 0.957, blue: 0.976),
                    Color(red: 0.906, green: 0.925, blue: 0.957)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [Color(red: 1.0, green: 0.81, blue: 0.53).opacity(0.40), Color.clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 420
            )
            RadialGradient(
                colors: [Color(red: 0.53, green: 0.71, blue: 1.0).opacity(0.38), Color.clear],
                center: .bottomTrailing,
                startRadius: 0,
                endRadius: 480
            )
        }
        .ignoresSafeArea()
    }
}

struct RootView: View {

    let coordinator: LyricsCoordinator

    private var snapshot: TrackSnapshot? { coordinator.monitor.snapshot }

    private var elapsedNow: TimeInterval {
        guard let snapshot else { return 0 }
        return snapshot.playbackElapsed(at: Date())
    }

    private var currentLyricIndex: Int? {
        coordinator.lyrics?.index(at: elapsedNow)
    }

    /// 非空歌词行的原文数组（翻译桥与列表共用同一顺序）。
    private var lyricLines: [LyricLine] { coordinator.lyrics?.lines ?? [] }

    private var nonEmptyLineTexts: [String] {
        lyricLines
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .map { $0.text }
    }

    private var translationPosition: Int {
        guard let current = currentLyricIndex else { return 0 }
        let count = lyricLines.prefix(upTo: min(current + 1, lyricLines.count))
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .count
        return max(0, count - 1)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                WhiteGlassBackdrop()

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        statusRow
                        nowPlayingSection
                        lyricsSection
                        infoCard
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 2)
                    .padding(.bottom, 120)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.immediately)

                floatingBar

                // Apple Translation 桥（iOS 18.0+）：为零尺寸视图，仅负责把当前句前后几句译成副行
                if #available(iOS 18.0, *), coordinator.translationEnabled {
                    LyricsTranslationBridge(
                        lines: nonEmptyLineTexts,
                        currentIndex: translationPosition
                    ) { original, translated in
                        coordinator.setTranslation(translated, for: original)
                    }
                }
            }
            .navigationTitle("灵动岛歌词")
            .navigationBarTitleDisplayMode(.large)
            .toolbarColorScheme(.light, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .preferredColorScheme(.light)
        }
    }

    // MARK: - 状态行

    private var statusRow: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(coordinator.isActive ? Color(red: 0.157, green: 0.655, blue: 0.271) : AppPalette.secondary.opacity(0.5))
                .frame(width: 7, height: 7)
                .shadow(color: coordinator.isActive ? Color(red: 0.157, green: 0.655, blue: 0.271).opacity(0.25) : .clear, radius: 2)
            Text(coordinator.isActive ? "实时活动运行中" : "实时活动未开启")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(AppPalette.secondary)
        }
        .padding(.top, 4)
    }

    // MARK: - 正在播放（L0 内容层，直接排在大标题下）

    @ViewBuilder
    private var nowPlayingSection: some View {
        if let snapshot {
            let elapsed = snapshot.playbackElapsed(at: Date())
            let progress: Double = snapshot.duration > 0
                ? min(max(elapsed / snapshot.duration, 0), 1)
                : 0

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 18) {
                    artworkView(data: snapshot.artworkData)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("正在播放")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(1.9)
                            .foregroundColor(AppPalette.secondary)
                        Text(snapshot.title.isEmpty ? "未知曲目" : snapshot.title)
                            .font(.system(size: 27, weight: .bold))
                            .tracking(-0.3)
                            .foregroundColor(AppPalette.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .padding(.top, 3)
                        Text(snapshot.artist.isEmpty ? "未知歌手" : snapshot.artist)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(AppPalette.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }

                VStack(spacing: 6) {
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(AppPalette.ink.opacity(0.12))
                            Capsule()
                                .fill(AppPalette.accent)
                                .frame(width: max(2, proxy.size.width * progress))
                        }
                    }
                    .frame(height: 3)

                    HStack {
                        Text(LyricsTimeFormat.clock(elapsed))
                        Spacer()
                        Text(LyricsTimeFormat.clock(snapshot.duration))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .foregroundColor(AppPalette.secondary)
                }
                .padding(.top, 16)
            }
            .padding(.top, 24)
        } else {
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.white.opacity(0.6))
                    Image(systemName: "music.note")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundColor(AppPalette.secondary)
                }
                .frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text("未在播放")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(AppPalette.ink)
                    Text("请先在 Apple Music 里播放一首歌")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(AppPalette.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 24)
        }
    }

    private func artworkView(data: Data?) -> some View {
        ZStack {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(0.65))
                Image(systemName: "music.note")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundColor(AppPalette.accent)
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color(red: 0.12, green: 0.16, blue: 0.24).opacity(0.28), radius: 16, x: 0, y: 10)
    }

    // MARK: - 歌词（L0 内容层，无卡片无描边；当前句 29pt 是全屏最大字）

    private var lyricsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("歌词")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(2)
                    .foregroundColor(AppPalette.secondary)
                Spacer()
                Text("\(coordinator.lyricsSourceLabel) · 时长已校验")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppPalette.secondary)
            }
            .padding(.top, 26)

            if let lines = coordinator.lyrics?.lines, !lines.isEmpty {
                let visible = lines.indices.filter {
                    !lines[$0].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(visible, id: \.self) { index in
                                lyricRow(
                                    text: lines[index].text,
                                    translation: coordinator.translationEnabled ? coordinator.translations[lines[index].text] : nil,
                                    index: index,
                                    current: currentLyricIndex
                                )
                                .id(index)
                            }
                        }
                        .padding(.vertical, 12)
                        .padding(.trailing, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 250)
                    .onChange(of: currentLyricIndex) { _, newValue in
                        guard let newValue else { return }
                        withAnimation(.easeInOut(duration: 0.3)) {
                            proxy.scrollTo(newValue, anchor: .center)
                        }
                    }
                    .onAppear {
                        if let current = currentLyricIndex {
                            proxy.scrollTo(current, anchor: .center)
                        }
                    }
                }
                .padding(.top, 4)
            } else {
                let plain = (coordinator.lyrics?.plainText ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let headline = (plain.isEmpty || plain.hasPrefix("暂无歌词")) ? "暂无歌词" : plain
                VStack(alignment: .leading, spacing: 8) {
                    Text(headline)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(AppPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("可到「设置 → 歌词匹配」搜索多源候选（LRCLIB / 网易云 / QQ 音乐 / 酷狗）、从文件导入 .lrc，或手动粘贴歌词，点选后会自动记住。")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(AppPalette.secondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 12)
            }
        }
    }

    private func lyricRow(text: String, translation: String?, index: Int, current: Int?) -> some View {
        let isCurrent = (index == current)
        let isPrevious = (current != nil && index < current!)
        let isNext = (current != nil && index == current! + 1)

        let size: CGFloat = isCurrent ? 29 : (isNext ? 19 : (isPrevious ? 17 : 16))
        let weight: Font.Weight = isCurrent ? .bold : (isNext ? .semibold : .medium)
        let color: Color = isCurrent ? AppPalette.ink : (isNext ? AppPalette.ink2 : AppPalette.secondary)
        let translated = (translation ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 3) {
            Text(text)
                .font(.system(size: size, weight: weight))
                .tracking(isCurrent ? -0.3 : 0.1)
                .foregroundColor(color)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            if !translated.isEmpty, translated != text {
                Text(translated)
                    .font(.system(size: isCurrent ? 16 : 13.5, weight: isCurrent ? .semibold : .medium))
                    .foregroundColor(isCurrent ? AppPalette.ink2 : AppPalette.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.25), value: isCurrent)
    }

    // MARK: - 不透明白卡：外观 + 设置（不是玻璃，只是内容分组）

    private var infoCard: some View {
        VStack(spacing: 0) {
            // 外观：单主题后的静态信息行（原风格画廊下线）
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.white, Color(red: 0.87, green: 0.91, blue: 0.96)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(AppPalette.ink)
                }
                .frame(width: 34, height: 34)
                .shadow(color: Color.black.opacity(0.10), radius: 4, x: 0, y: 2)

                VStack(alignment: .leading, spacing: 1) {
                    Text(IslandTheme.whiteGlass.displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(AppPalette.ink)
                    Text("唯一外观 · \(IslandTheme.whiteGlass.subtitle)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(AppPalette.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: 8)
                AppearanceSwatch()
            }
            .frame(minHeight: 64)
            .padding(.horizontal, 16)

            Rectangle()
                .fill(AppPalette.ink.opacity(0.08))
                .frame(height: 0.5)
                .padding(.leading, 62)

            NavigationLink {
                SettingsView(coordinator: coordinator)
            } label: {
                HStack(spacing: 13) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.184, green: 0.592, blue: 1.0),
                                        AppPalette.accent
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    .frame(width: 34, height: 34)
                    .shadow(color: AppPalette.accent.opacity(0.35), radius: 5, x: 0, y: 3)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("设置")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(AppPalette.ink)
                        Text("滚动速度 · 后台保活 · 歌词匹配")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(AppPalette.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppPalette.ink.opacity(0.32))
                }
                .frame(minHeight: 64)
                .padding(.horizontal, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.white.opacity(0.92))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(AppPalette.ink.opacity(0.06), lineWidth: 0.5)
        )
        .shadow(color: Color(red: 0.12, green: 0.16, blue: 0.24).opacity(0.10), radius: 14, x: 0, y: 8)
        .padding(.top, 26)
    }

    // MARK: - L1 浮动玻璃栏（全屏唯一常驻玻璃）

    private var floatingBar: some View {
        let disabled = snapshot == nil
        return Button {
            coordinator.isActive ? coordinator.deactivate() : coordinator.activate()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: coordinator.isActive ? "stop.fill" : "play.fill")
                    .font(.system(size: 15, weight: .bold))
                Text(coordinator.isActive ? "关闭灵动岛歌词" : "开启灵动岛歌词")
                    .font(.system(size: 16, weight: .bold))
                    .tracking(0.2)
            }
            .foregroundColor(disabled ? AppPalette.secondary : .white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(disabled ? AppPalette.ink.opacity(0.08) : AppPalette.accent)
            )
            .shadow(
                color: disabled ? .clear : AppPalette.accent.opacity(0.38),
                radius: 12,
                x: 0,
                y: 8
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .padding(7)
        .background(
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.72), Color.white.opacity(0.44)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        )
        .overlay(
            Capsule().stroke(
                LinearGradient(
                    colors: [Color.white.opacity(0.95), Color.white.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
        )
        .shadow(color: Color(red: 0.10, green: 0.14, blue: 0.24).opacity(0.22), radius: 20, x: 0, y: 12)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }
}

// MARK: - Apple Translation 桥（iOS 18.0+）

/// 零尺寸视图：监听当前句附近 5 行歌词，缺译文时启动 Translation 会话逐句翻译。
/// 语言按原文字符判断：含中日韩字符的原文译为英文，其余译为简体中文。
/// 语言包未下载 / 语言不受支持时静默失败，原文照常显示，不影响任何主流程。
@available(iOS 18.0, *)
private struct LyricsTranslationBridge: View {

    let lines: [String]
    let currentIndex: Int
    let onTranslated: (String, String) -> Void

    @State private var configuration: TranslationSession.Configuration?

    private var batchKey: String {
        guard !lines.isEmpty else { return "empty" }
        let start = max(0, min(currentIndex, lines.count - 1))
        let end = min(lines.count, start + 5)
        return "\(start)-\(end)-\(lines.count)"
    }

    private var batch: [String] {
        guard !lines.isEmpty else { return [] }
        let start = max(0, min(currentIndex, lines.count - 1))
        let end = min(lines.count, start + 5)
        return Array(lines[start..<end]).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear { prepare() }
            .onChange(of: batchKey) { _, _ in prepare() }
            .translationTask(configuration) { session in
                await translateBatch(using: session)
            }
    }

    private func prepare() {
        let pending = batch
        guard !pending.isEmpty else {
            configuration = nil
            return
        }
        let sourceID = Self.detectSource(pending.joined())
        let targetID = sourceID.hasPrefix("zh") ? "en" : "zh-Hans"
        configuration = TranslationSession.Configuration(
            source: Locale.Language(identifier: sourceID),
            target: Locale.Language(identifier: targetID)
        )
    }

    private func translateBatch(using session: TranslationSession) async {
        for line in batch {
            do {
                let response = try await session.translate(line)
                let translated = response.targetText
                await MainActor.run {
                    onTranslated(line, translated)
                }
            } catch {
                // 语言包未下载 / 语言对不受支持：跳过该句
            }
        }
    }

    /// 粗略语种判断：中日韩字符占比 > 15% 视为中文，否则按英文处理。
    static func detectSource(_ text: String) -> String {
        let total = max(text.count, 1)
        var cjk = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0x3040...0x30FF, 0xAC00...0xD7AF:
                cjk += 1
            default:
                break
            }
        }
        return Double(cjk) / Double(total) > 0.15 ? "zh-Hans" : "en"
    }
}