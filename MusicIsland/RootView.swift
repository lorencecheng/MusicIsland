//
//  RootView.swift
//  MusicIsland · 主 App
//
//  四段式主界面：当前播放卡 / 歌词实时预览 / 风格画廊 / 设置入口，
//  底部固定主按钮「开启 / 关闭 灵动岛歌词」。
//  视觉基调为深色底、克制留白、字体层级分明，不使用图标 emoji。
//

import SwiftUI
import UIKit

struct RootView: View {

    let coordinator: LyricsCoordinator

    private var snapshot: TrackSnapshot? { coordinator.monitor.snapshot }
    private var elapsed: TimeInterval { snapshot?.elapsed ?? 0 }
    private var currentIndex: Int? { coordinator.lyrics?.index(at: elapsed) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    nowPlayingCard
                    lyricsPreviewSection
                    ThemeGalleryView(coordinator: coordinator)
                    settingsLink
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 104)
            }
            .background(IslandBackground())
            .navigationTitle("灵动岛歌词")
            .navigationBarTitleDisplayMode(.large)
            .safeAreaInset(edge: .bottom) { mainButton }
        }
    }

    // MARK: - 当前播放卡

    private var nowPlayingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let snapshot {
                HStack(spacing: 16) {
                    artworkView
                    VStack(alignment: .leading, spacing: 6) {
                        Text(snapshot.title.isEmpty ? "未知曲目" : snapshot.title)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Text(snapshot.artist.isEmpty ? "未知歌手" : snapshot.artist)
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.55))
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Circle()
                                .fill(snapshot.isPlaying ? Color.accentColor : Color.white.opacity(0.3))
                                .frame(width: 6, height: 6)
                            Text("\(LyricsTimeFormat.clock(snapshot.elapsed)) / \(LyricsTimeFormat.clock(snapshot.duration))")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(.white.opacity(0.45))
                        }
                    }
                    Spacer()
                }
            } else {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                        Image(systemName: "music.note")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundColor(.white.opacity(0.35))
                    }
                    .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("未在播放")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.white.opacity(0.8))
                        Text("请先在 Apple Music 里播放一首歌")
                            .font(.system(size: 13))
                            .foregroundColor(.white.opacity(0.45))
                    }
                    Spacer()
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var artworkView: some View {
        ZStack {
            if let data = snapshot?.artworkData, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accentColor.opacity(0.18))
                Image(systemName: "music.note")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundColor(.accentColor)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - 歌词实时预览

    private var lyricsPreviewSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("当前歌词")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(0.45))

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if let lines = coordinator.lyrics?.lines, !lines.isEmpty {
                            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                                lyricRow(line: line, isCurrent: index == currentIndex)
                                    .id(index)
                            }
                        } else {
                            Text(coordinator.lyrics?.plainText ?? "暂无歌词 · 正在为你匹配")
                                .font(.system(size: 15))
                                .foregroundColor(.white.opacity(0.45))
                                .lineLimit(3)
                        }
                    }
                    .padding(.vertical, 6)
                }
                .frame(maxHeight: 240)
                .onChange(of: currentIndex) { _, newValue in
                    guard let newValue else { return }
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private func lyricRow(line: LyricLine, isCurrent: Bool) -> some View {
        HStack(spacing: 10) {
            if isCurrent {
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(width: 2, height: 16)
            }
            Text(line.text.isEmpty ? " " : line.text)
                .font(.system(size: isCurrent ? 16 : 15, weight: isCurrent ? .semibold : .regular))
                .foregroundColor(isCurrent ? .white : .white.opacity(0.5))
                .lineLimit(1)
            Spacer()
        }
    }

    // MARK: - 设置入口

    private var settingsLink: some View {
        NavigationLink {
            SettingsView(coordinator: coordinator)
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                    Image(systemName: "gearshape")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(.white.opacity(0.7))
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("设置")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white)
                    Text("滚动、保活、缓存与歌词匹配")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.45))
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white.opacity(0.3))
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
        }
    }

    // MARK: - 底部主按钮

    private var mainButton: some View {
        let disabled = snapshot == nil
        return Button {
            coordinator.isActive ? coordinator.deactivate() : coordinator.activate()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: coordinator.isActive ? "stop.circle.fill" : "play.circle.fill")
                    .font(.system(size: 20))
                Text(coordinator.isActive ? "关闭灵动岛歌词" : "开启灵动岛歌词")
                    .font(.system(size: 17, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .foregroundColor(disabled ? .white.opacity(0.35) : .white)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(disabled ? Color.white.opacity(0.08) : Color.accentColor)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }
}

/// 全局深色底：接近黑的冷灰，避免纯白背景带来的模板感。
private struct IslandBackground: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.075, green: 0.075, blue: 0.09),
                Color(red: 0.04, green: 0.04, blue: 0.05)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}
