//
//  SettingsView.swift
//  MusicIsland · 主 App
//
//  设置页：滚动开关、后台保活开关、重新匹配、手动粘贴 LRC、清缓存、LRCLIB 状态。
//  所有开关与动作都转发给 Coordinator，视图不持有网络或缓存逻辑。
//

import SwiftUI

struct SettingsView: View {

    @Bindable var coordinator: LyricsCoordinator

    @State private var isPastePresented = false
    @State private var pasteText = ""

    private var hasSnapshot: Bool {
        coordinator.monitor.snapshot?.isEmpty == false
    }

    var body: some View {
        List {
            Section {
                Toggle("像素滚动歌词", isOn: $coordinator.marqueeScrollEnabled)
                Toggle("后台保活", isOn: $coordinator.keepAliveEnabled)
                Text("实验性：保活用于后台持续同步歌词，App Store 审核存在风险。")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.45))
            } header: {
                Text("播放与滚动")
            }

            Section {
                Button {
                    coordinator.refreshMatch()
                } label: {
                    SettingsRowLabel(title: "重新匹配歌词", symbol: "arrow.triangle.2.circlepath")
                }
                .disabled(!hasSnapshot)

                Button {
                    pasteText = ""
                    isPastePresented = true
                } label: {
                    SettingsRowLabel(title: "手动粘贴 LRC", symbol: "doc.on.clipboard")
                }
                .disabled(!hasSnapshot)

                HStack {
                    Text("LRCLIB 状态")
                    Spacer()
                    Text(coordinator.providerStatus)
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.5))
                }

                HStack {
                    Text("缓存歌曲")
                    Spacer()
                    Text("\(coordinator.cachedSongCount) 首")
                        .font(.system(size: 13))
                        .foregroundColor(.white.opacity(0.5))
                }

                Button(role: .destructive) {
                    coordinator.clearCache()
                } label: {
                    SettingsRowLabel(title: "清空歌词缓存", symbol: "trash", destructive: true)
                }
            } header: {
                Text("歌词匹配")
            } footer: {
                if !hasSnapshot {
                    Text("请先在 Apple Music 里播放一首歌，再进行匹配或粘贴。")
                        .font(.system(size: 12))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(IslandSettingsBackground())
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $isPastePresented) {
            pasteSheet
        }
    }

    // MARK: - 粘贴 Sheet

    private var pasteSheet: some View {
        NavigationStack {
            ZStack(alignment: .topLeading) {
                if pasteText.isEmpty {
                    Text("粘贴 LRC 或纯文本歌词，将覆盖当前歌曲的缓存。")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.4))
                        .padding(16)
                }
                TextEditor(text: $pasteText)
                    .font(.system(size: 15, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(8)
            }
            .background(Color(red: 0.05, green: 0.05, blue: 0.06))
            .navigationTitle("粘贴 LRC 歌词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        isPastePresented = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        coordinator.pasteLyrics(pasteText)
                        isPastePresented = false
                    }
                    .disabled(pasteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - 行标签

private struct SettingsRowLabel: View {

    let title: String
    let symbol: String
    var destructive: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(destructive ? .red : .white.opacity(0.7))
            Text(title)
                .font(.system(size: 15))
                .foregroundColor(destructive ? .red : .white)
            Spacer()
        }
    }
}

private struct IslandSettingsBackground: View {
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
