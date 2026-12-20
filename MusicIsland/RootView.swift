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

/// 专辑封面取色：把封面平均色映射为两组光晕色，供背景与玻璃 tint 使用。
enum ArtworkPalette {
    static let warm = Color(red: 1.0, green: 0.81, blue: 0.53)
    static let cool = Color(red: 0.53, green: 0.71, blue: 1.0)

    static func tints(from data: Data?) -> (Color, Color) {
        guard let data, let image = UIImage(data: data), let cg = image.cgImage else {
            return (warm, cool)
        }
        let avg = averageColor(cg)
        let primary = Color(
            red: min(1.0, avg.0 * 1.10 + 0.04),
            green: min(1.0, avg.1 * 1.08 + 0.03),
            blue: min(1.0, avg.2 * 1.08 + 0.04)
        )
        let secondary = Color(
            red: max(0.0, min(1.0, 0.85 - avg.0 * 0.55)),
            green: max(0.0, min(1.0, 0.55 + avg.1 * 0.28)),
            blue: max(0.0, min(1.0, 0.72 + avg.2 * 0.25))
        )
        return (primary, secondary)
    }

    private static func averageColor(_ cg: CGImage) -> (Double, Double, Double) {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return (1.0, 0.82, 0.6) }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Double(pixel[0]) / 255.0, Double(pixel[1]) / 255.0, Double(pixel[2]) / 255.0)
    }
}

/// 浅色光晕底：全屏重度模糊的当前专辑封面取色光晕 + 暖冷双光 + 白→雾蓝渐变。
/// 白玻璃控件浮在它上面，才有「背后有东西」的真实通透感。
struct WhiteGlassBackdrop: View {
    var artworkData: Data? = nil

    private var tints: (Color, Color) { ArtworkPalette.tints(from: artworkData) }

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
            if let artworkData, let image = UIImage(data: artworkData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .blur(radius: 92, opaque: true)
                    .saturation(1.55)
                    .opacity(0.46)
                    .scaleEffect(1.18)
                    .clipped()
            }
            RadialGradient(
                colors: [tints.0.opacity(0.52), Color.clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: 520
            )
            RadialGradient(
                colors: [tints.1.opacity(0.44), Color.clear],
                center: .bottomTrailing,
                startRadius: 0,
                endRadius: 560
            )
            LinearGradient(
                colors: [Color.white.opacity(0.30), Color.white.opacity(0.06)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        // v1.7：不再对整棵背景树做隐式动画（封面异步到达时首帧动画会触发布局测量抖动）；
        // 外层强制裁剪，避免 blur + scaleEffect 的过绘内容影响首帧尺寸。
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .ignoresSafeArea()
    }
}

// MARK: - v1.6 白玻璃材质：iOS 26 原生 Liquid Glass，旧系统高保真 Material 替代

private struct GlassFallbackModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(shape.fill(.ultraThinMaterial))
            .background(
                shape.fill(
                    LinearGradient(
                        colors: [
                            (tint ?? Color.white).opacity(0.52),
                            Color.white.opacity(0.16),
                            Color.white.opacity(0.34)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            )
            .overlay(
                shape.stroke(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.98),
                            Color.white.opacity(0.36),
                            Color.white.opacity(0.72)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
            )
            .overlay(shape.inset(by: 1).stroke(Color.white.opacity(0.30), lineWidth: 0.5))
            .shadow(color: Color(red: 0.08, green: 0.12, blue: 0.22).opacity(0.20), radius: 22, x: 0, y: 12)
    }
}

extension View {
    /// 统一白玻璃：iOS 26+ 走原生 Liquid Glass（真机 iOS 27.3 获得折射高光与触感交互），
    /// 旧系统 / 旧编译器回退到 Material + 镜面高光描边 + 内阴影。
    @ViewBuilder
    func musicIslandGlass(cornerRadius: CGFloat, tint: Color? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(
                .regular.tint(tint ?? Color.clear).interactive(),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else {
            self.modifier(GlassFallbackModifier(cornerRadius: cornerRadius, tint: tint))
        }
        #else
        self.modifier(GlassFallbackModifier(cornerRadius: cornerRadius, tint: tint))
        #endif
    }
}

struct RootView: View {

    let coordinator: LyricsCoordinator

    /// 首次启动引导（一次性，App Group 持久化标记；设置页可重看）。
    @State private var showOnboarding = false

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
            // v1.7：背景改为 background 修饰器（不参与 ZStack 布局测量），彻底消除冷启动首帧尺寸异常。
            .background {
                WhiteGlassBackdrop(artworkData: snapshot?.artworkData)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .navigationTitle("灵动岛歌词")
            .navigationBarTitleDisplayMode(.large)
            .toolbarColorScheme(.light, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .preferredColorScheme(.light)
            .sensoryFeedback(.selection, trigger: coordinator.lyricOffset)
            .sensoryFeedback(.success, trigger: coordinator.isActive)
            .sheet(isPresented: $showOnboarding, onDismiss: {
                UserDefaults(suiteName: MusicIslandConfig.appGroupID)?
                    .set(true, forKey: OnboardingView.shownKey)
            }) {
                OnboardingView()
            }
            .onAppear {
                let defaults = UserDefaults(suiteName: MusicIslandConfig.appGroupID)
                if defaults?.bool(forKey: OnboardingView.shownKey) != true {
                    showOnboarding = true
                }
            }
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
            // v1.7：首帧快照可能 duration=0 / elapsed=NaN → 进度条宽度会算出 NaN/Infinity 撑坏布局；
            // 统一收敛为有限值，布局只依赖明确尺寸。
            let rawDuration = snapshot.duration
            let safeDuration: TimeInterval = (rawDuration.isFinite && rawDuration > 0) ? rawDuration : 0
            let rawElapsed = snapshot.playbackElapsed(at: Date())
            let elapsed: TimeInterval = rawElapsed.isFinite ? max(0, rawElapsed) : 0
            let clampedElapsed: TimeInterval = safeDuration > 0 ? min(elapsed, safeDuration) : elapsed
            let progress: Double = safeDuration > 0
                ? min(max(clampedElapsed / safeDuration, 0), 1)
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
                                .fill(
                                    LinearGradient(
                                        colors: [Color(red: 0.30, green: 0.68, blue: 1.0), AppPalette.accent],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: barWidth(proxyWidth: proxy.size.width, progress: progress))
                                .shadow(color: AppPalette.accent.opacity(0.45), radius: 6, x: 0, y: 0)
                                .animation(.easeInOut(duration: 0.35), value: progress)
                        }
                    }
                    .frame(height: 3)

                    HStack {
                        Text(LyricsTimeFormat.clock(clampedElapsed))
                        Spacer()
                        Text(LyricsTimeFormat.clock(safeDuration))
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

    private func barWidth(proxyWidth: CGFloat, progress: Double) -> CGFloat {
        guard proxyWidth.isFinite, proxyWidth > 0, progress.isFinite else { return 2 }
        let width = proxyWidth * CGFloat(min(max(progress, 0), 1))
        return width.isFinite ? max(2, min(width, proxyWidth)) : 2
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
        .clipped()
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

                offsetControls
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
        .scaleEffect(isCurrent ? 1.0 : 0.985, anchor: .leading)
        .opacity(isCurrent ? 1.0 : (isNext ? 0.94 : 0.82))
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: isCurrent)
        .animation(.easeInOut(duration: 0.28), value: translation)
        .accessibilityElement(children: .combine)
    }

    /// 歌词偏移校准：±0.5s 步进，按歌曲持久化，与进度锚点解耦。
    private var offsetControls: some View {
        HStack(spacing: 8) {
            Button {
                coordinator.adjustLyricOffset(by: -0.5)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 30, height: 28)
            }
            .buttonStyle(.bordered)
            .tint(AppPalette.accent)
            .accessibilityLabel("歌词延后 0.5 秒")

            Text(String(format: "歌词偏移 %+.1fs", coordinator.lyricOffset))
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundColor(AppPalette.secondary)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.25), value: coordinator.lyricOffset)

            Button {
                coordinator.adjustLyricOffset(by: 0.5)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 30, height: 28)
            }
            .buttonStyle(.bordered)
            .tint(AppPalette.accent)
            .accessibilityLabel("歌词提前 0.5 秒")

            if coordinator.lyricOffset != 0 {
                Button("归零") {
                    coordinator.resetLyricOffset()
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppPalette.accent)
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 4)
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
                        Text("偏移校准 · 繁简转换 · 歌词匹配")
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .musicIslandGlass(cornerRadius: 24, tint: ArtworkPalette.tints(from: snapshot?.artworkData).0.opacity(0.18))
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
        .frame(maxWidth: .infinity)
        .padding(7)
        .musicIslandGlass(cornerRadius: 33, tint: AppPalette.accent.opacity(0.10))
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }
}

// MARK: - 首次启动引导与权限说明（v1.7）

/// 一次性引导：工作原理 / 实时活动权限 / 后台保活说明与风险。设置页「使用引导」可重看。
struct OnboardingView: View {

    static let shownKey = "island.onboarding.shown.v1"

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("灵动岛歌词")
                            .font(.system(size: 30, weight: .bold))
                            .tracking(-0.4)
                            .foregroundColor(AppPalette.ink)
                        Text("把 Apple Music 正在唱的歌词，送到锁屏与灵动岛。")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(AppPalette.secondary)
                    }
                    .padding(.top, 8)

                    guideRow(
                        symbol: "music.note.list",
                        title: "怎么用",
                        detail: "先在 Apple Music 播放一首歌，回到本页点「开启灵动岛歌词」。锁屏卡片只显示三行歌词；灵动岛左侧滚动当前句，长按展开可切歌。"
                    )
                    guideRow(
                        symbol: "lock.open.display",
                        title: "需要「实时活动」权限",
                        detail: "首次开启时系统会请求实时活动权限。若误点了拒绝，可到 系统设置 → MusicIsland → 实时活动 重新允许，否则锁屏与灵动岛不会显示。"
                    )
                    guideRow(
                        symbol: "waveform",
                        title: "后台保活（可关）",
                        detail: "为在后台持续同步进度，App 会播放一段无声音频保活，属实验性能力、略增耗电；可在 设置 → 后台保活 关闭。关闭后锁屏仍由系统计时自走，回前台会自动追帧。"
                    )
                    guideRow(
                        symbol: "character.book.closed",
                        title: "歌词与翻译",
                        detail: "自动从 LRCLIB / 网易云 / QQ 音乐 / 酷狗匹配逐行歌词，繁体自动转简体；译文优先用源站翻译，缺失时由系统翻译兜底（iOS 18+）。匹配不准可在设置里搜索候选或粘贴 LRC。"
                    )
                    guideRow(
                        symbol: "square.grid.2x2",
                        title: "负一屏小组件",
                        detail: "长按桌面 → 编辑 → 添加小组件 → 搜索「MusicIsland 歌词」，支持小 / 中尺寸与锁屏矩形小组件。小组件刷新由系统调度，逐句实时性以锁屏实时活动为准。"
                    )

                    Button {
                        dismiss()
                    } label: {
                        Text("开始使用")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 25, style: .continuous)
                                    .fill(AppPalette.accent)
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
            .background(WhiteGlassBackdrop())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(AppPalette.accent)
                }
            }
            .preferredColorScheme(.light)
        }
    }

    private func guideRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.72))
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(AppPalette.accent)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(AppPalette.ink)
                Text(detail)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(AppPalette.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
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