//
//  SettingsView.swift
//  MusicIsland · 主 App（v1.4 · 苹果白色玻璃）
//
//  设置页：滚动开关、后台保活开关、重新匹配、手动粘贴 LRC、清缓存、LRCLIB 状态。
//  浅色 inset grouped 列表（系统白卡）直接浮在浅色光晕底上；强调色统一 #0071EC。
//  所有开关与动作都转发给 Coordinator，视图不持有网络或缓存逻辑。
//

import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {

    @Bindable var coordinator: LyricsCoordinator

    @State private var isPastePresented = false
    @State private var isCarModePresented = false
    @State private var isSearchPresented = false
    @State private var isFileImporterPresented = false
    @State private var isClearCacheConfirmPresented = false
    @State private var isOnboardingPresented = false
    @State private var pasteText = ""
    @State private var searchTitle = ""
    @State private var searchArtist = ""
    @State private var importError: String?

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
                Toggle("繁体歌词转简体", isOn: $coordinator.simplifiedEnabled)
                    .tint(AppPalette.accent)
                Button {
                    isCarModePresented = true
                } label: {
                    SettingsRowLabel(title: "车载模式（横屏大字）", symbol: "car.fill")
                }
                Button {
                    isOnboardingPresented = true
                } label: {
                    SettingsRowLabel(title: "使用引导与权限说明", symbol: "questionmark.circle")
                }
                Text("实验性：保活用于后台持续同步歌词，App Store 审核存在风险。")
                    .font(.system(size: 12))
                    .foregroundColor(AppPalette.secondary)
            } header: {
                Text("播放与滚动")
            }

            Section {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(coordinator.monitor.progressDiagnostic)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(AppPalette.secondary)
                            .textSelection(.enabled)
                        Text("实时判断：① 第一行来源为 MediaRemote，或 player 后面没有[冻结]；② 第二行 playing=1。满足这两条，卡片就会按实时时间推进；若出现[冻结]/无返回且 playing=0，卡片会停在锚点。")
                            .font(.system(size: 12))
                            .foregroundColor(AppPalette.secondary)
                    }
                    .padding(.vertical, 4)
                } label: {
                    Label("播放进度诊断（开发者）", systemImage: "waveform.path.ecg")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(AppPalette.ink)
                }
            }

            Section {
                HStack {
                    Text("当前偏移")
                        .foregroundColor(AppPalette.ink)
                    Spacer()
                    Text(String(format: "%+.1fs", coordinator.lyricOffset))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundColor(AppPalette.accent)
                }
                HStack(spacing: 10) {
                    Button {
                        coordinator.adjustLyricOffset(by: -0.5)
                    } label: {
                        Label("延后 0.5s", systemImage: "minus.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(AppPalette.accent)
                    .disabled(!hasSnapshot)
                    Button("归零") {
                        coordinator.resetLyricOffset()
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .buttonStyle(.bordered)
                    .disabled(!hasSnapshot || coordinator.lyricOffset == 0)
                    Button {
                        coordinator.adjustLyricOffset(by: 0.5)
                    } label: {
                        Label("提前 0.5s", systemImage: "plus.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(AppPalette.accent)
                    .disabled(!hasSnapshot)
                }
            } header: {
                Text("歌词偏移校准（按歌曲记住）")
            } footer: {
                Text("正偏移 = 歌词提前出现，负偏移 = 歌词延后；每首歌单独持久化，与播放进度锚点互不影响。")
                    .font(.system(size: 12))
                    .foregroundColor(AppPalette.secondary)
            }

            Section {
                Button {
                    let snap = coordinator.monitor.snapshot
                    searchTitle = snap?.title ?? ""
                    searchArtist = snap?.artist ?? ""
                    coordinator.searchResults = []
                    coordinator.searchStatus = ""
                    isSearchPresented = true
                } label: {
                    SettingsRowLabel(title: "搜索歌词（多源）", symbol: "magnifyingglass")
                }
                .disabled(!hasSnapshot)

                Button {
                    isFileImporterPresented = true
                } label: {
                    SettingsRowLabel(title: "从文件导入 .lrc", symbol: "doc.badge.plus")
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
                    Text("歌词源状态")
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
                    isClearCacheConfirmPresented = true
                } label: {
                    SettingsRowLabel(title: "清空歌词缓存", symbol: "trash", destructive: true)
                }
                .confirmationDialog(
                    "清空全部歌词缓存？",
                    isPresented: $isClearCacheConfirmPresented,
                    titleVisibility: .visible
                ) {
                    Button("清空 \(coordinator.cachedSongCount) 首缓存", role: .destructive) {
                        coordinator.clearCache()
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("已匹配与手动绑定的歌词文本都会删除，下次播放需要重新匹配；封面缩略图不受影响。")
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
        .background(WhiteGlassBackdrop(artworkData: coordinator.monitor.snapshot?.artworkData))
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.light, for: .navigationBar)
        .preferredColorScheme(.light)
        .sheet(isPresented: $isPastePresented) {
            pasteSheet
        }
        .sheet(isPresented: $isSearchPresented) {
            searchSheet
        }
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [UTType(filenameExtension: "lrc") ?? .plainText, .plainText, .text],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .alert(
            "导入失败",
            isPresented: Binding(
                get: { importError != nil },
                set: { if !$0 { importError = nil } }
            )
        ) {
            Button("好", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "")
        }
        .fullScreenCover(isPresented: $isCarModePresented) {
            CarModeView(coordinator: coordinator)
        }
        .sheet(isPresented: $isOnboardingPresented) {
            OnboardingView()
        }
    }

    // MARK: - 文件导入 .lrc

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                importError = "读取文件失败，请确认文件仍在本机。"
                return
            }
            let text = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .utf16)
                ?? String(data: data, encoding: .unicode)
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                importError = "文件内容为空或编码不支持（请用 UTF-8 的 .lrc）。"
                return
            }
            coordinator.pasteLyrics(text)
        case .failure(let error):
            importError = error.localizedDescription
        }
    }

    // MARK: - 搜索歌词 Sheet（多源候选）

    private var searchSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    TextField("歌名", text: $searchTitle)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                    TextField("歌手（可留空）", text: $searchArtist)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                    Button {
                        coordinator.searchLyrics(title: searchTitle, artist: searchArtist)
                    } label: {
                        HStack(spacing: 8) {
                            if coordinator.isSearching {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(coordinator.isSearching ? "搜索中…" : "搜索四个歌词源")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(AppPalette.accent)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(coordinator.isSearching || searchTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if !coordinator.searchStatus.isEmpty {
                        Text(coordinator.searchStatus)
                            .font(.system(size: 12))
                            .foregroundColor(AppPalette.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)

                List(coordinator.searchResults) { result in
                    Button {
                        coordinator.applySearchResult(result)
                        isSearchPresented = false
                    } label: {
                        searchResultRow(result)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.white.opacity(0.75))
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .overlay {
                    if coordinator.searchResults.isEmpty && !coordinator.isSearching {
                        Text("输入歌名 / 歌手后点「搜索」。\n结果会显示来源、时长与首句预览，点选即绑定。")
                            .font(.system(size: 13))
                            .foregroundColor(AppPalette.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                }
            }
            .background(WhiteGlassBackdrop(artworkData: coordinator.monitor.snapshot?.artworkData))
            .navigationTitle("搜索歌词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { isSearchPresented = false }
                }
            }
        }
        .preferredColorScheme(.light)
    }

    private func searchResultRow(_ result: LyricsSearchResult) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(result.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(AppPalette.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(result.source)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppPalette.accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(AppPalette.accent.opacity(0.12)))
            }
            Text(result.artist)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(AppPalette.secondary)
                .lineLimit(1)
            HStack(spacing: 6) {
                Text(result.duration > 0 ? LyricsTimeFormat.clock(result.duration) : "时长未知")
                    .monospacedDigit()
                Text("·")
                Text(result.preview.isEmpty ? "无首句预览" : result.preview)
                    .lineLimit(1)
            }
            .font(.system(size: 12))
            .foregroundColor(AppPalette.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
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