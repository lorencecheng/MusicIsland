//
//  MusicIslandApp.swift
//  MusicIsland · 主 App
//
//  App 入口：只负责装配 Coordinator 与场景生命周期转发，不写业务逻辑。
//  业务编排全部在 LyricsCoordinator，UI 在 RootView 及其子视图。
//

import SwiftUI

@main
struct MusicIslandApp: App {

    @State private var coordinator: LyricsCoordinator
    @Environment(\.scenePhase) private var scenePhase

    init() {
        _coordinator = State(initialValue: LyricsCoordinator())
    }

    var body: some Scene {
        WindowGroup {
            RootView(coordinator: coordinator)
                .onChange(of: scenePhase) { _, phase in
                    coordinator.handle(scenePhase: phase)
                }
        }
    }
}
