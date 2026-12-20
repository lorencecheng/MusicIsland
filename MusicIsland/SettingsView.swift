//
//  SettingsView.swift
//  MusicIsland · 主 App（v1.4 · 苹果白色玻璃）
//
//  设置页：滚动开关、后台保活开关、重新匹配、手动粘贴 LRC、清缓存、LRCLIB 状态。
//  浅色 inset grouped 列表（系统白卡）直接浮在浅色光晕底上；强调色统一 #0071EC。
//  所有开关与动作都转发给 Coordinator，视图不持有网络或缓存逻辑。
//

import SwiftUI

struct SettingsView: View {

    @Bindable var coordinator: LyricsCoordinator

    @State private var isPastePresented = false
    @State private var isCarModePresented = false
    @State private var pasteText = ""

    private var hasSnapshot: Bool {
        coordinator.monitor.snapshot?.isEmpty == false
    }

    var body: some View {
        List {
            Section {
                Toggle("像素滚动歌词", isOn: $coordinator.marqueeScrollEnabled)
                    .tint(AppPalette.accent)
                Toggle("后台保活", isOn: $coordinator.keepAliveEnabled)
                    .tint(AppPalette.accent)
                Toggle("歌词翻译（译文副行）", isOn: $coordinator.translationEnabled)
                    .tint(AppPalette.accent)
                Button {
                    isCarModePresented = true
                } label: {
                    SettingsRowLabel(title: "车载模式（横屏大字）", symbol: "car.fill")
                }
                Text("实验性：保活用于后台持续同步歌词，App Store 审核存在风险。")
                    .font(.system(size: 12))
                    .foregroundColor(AppPalette.secondary)
            } header: {
                Text("播放与滚动")
            }

            Section {
                Text(coordinator.monitor.progressDiagnostic)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(AppPalette.secondary)
                    .textSelection(.enabled)
            } header: {
                Text("播放进度诊断")
            } footer: {
                Text("真机核对用：注明当前采用的进度来源与各路原始读数。锁屏/灵动岛时间应与 Apple Music 播放器一致（误差 ≤1 秒）。")
                    .font(.system(size: 12))
                    .foregroundColor(AppPalette.secondary)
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
                        .foregroundColor(AppPalette.ink)
                    Spacer()
                    Text(coordinator.providerStatus)
                        .font(.system(size: 13))
                        .foregroundColor(AppPalette.secondary)
                        .multilineTextAlignment(.trailing)
                }

                HStack {
                    Text("缓存歌曲")
                        .foregroundColor(AppPalette.ink)
                    Spacer()
                    Text("\(coordinator.cachedSongCount) 首")
                        .font(.system(size: 13))
                        .foregroundColor(AppPalette.secondary)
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
                        .foregroundColor(AppPalette.secondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(WhiteGlassBackdrop())
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.light, for: .navigationBar)
        .preferredColorScheme(.light)
        .sheet(isPresented: $isPastePresented) {
            pasteSheet
        }
        .fullScreenCover(isPresented: $isCarModePresented) {
            CarModeView(coordinator: coordinator)
        }
    }

    // MARK: - 粘贴 Sheet

    private var pasteSheet: some View {
        NavigationStack {
            ZStack(alignment: .topLeading) {
                Color(red: 0.973, green: 0.978, blue: 0.988)
                    .ignoresSafeArea()
                if pasteText.isEmpty {
                    Text("粘贴 LRC 或纯文本歌词，将覆盖当前歌曲的缓存。")
                        .font(.system(size: 14))
                        .foregroundColor(AppPalette.secondary)
                        .padding(.horizontal, 16)
                        .padding(.top, 16)
                }
                TextEditor(text: $pasteText)
                    .font(.system(size: 15, design: .monospaced))
                    .foregroundColor(AppPalette.ink)
                    .scrollContentBackground(.hidden)
                    .padding(8)
            }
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
        .preferredColorScheme(.light)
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
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 22)
                .foregroundColor(destructive ? .red : AppPalette.accent)
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(destructive ? .red : AppPalette.ink)
            Spacer()
        }
    }
}