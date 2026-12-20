//
//  MusicIslandApp.swift
//  MusicIsland · 主 App
//
//  App 入口：只负责装配 Coordinator 与场景生命周期转发，不写业务逻辑。
//  业务编排全部在 LyricsCoordinator，UI 在 RootView 及其子视图。
//

import SwiftUI
import UIKit

@main
struct MusicIslandApp: App {

    @State private var coordinator: LyricsCoordinator
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Self.configureNavigationBarAppearance()
        _coordinator = State(initialValue: LyricsCoordinator())
    }

    /// v1.4：全 App 唯一主题「苹果白色玻璃」= 纯浅色界面（Info.plist UIUserInterfaceStyle=Light + preferredColorScheme(.light)）。
    /// 这里兜底一层 UIKit 外观：大标题 / 内联小标题一律墨色 #0B0D12，滚动到顶部时导航栏透明（露出浅色光晕底），
    /// 滚动后切到系统浅色毛玻璃，彻底杜绝旧版「黑字压黑底」。
    private static func configureNavigationBarAppearance() {
        let ink = UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 1)

        let scrollEdge = UINavigationBarAppearance()
        scrollEdge.configureWithTransparentBackground()
        scrollEdge.shadowColor = .clear
        scrollEdge.titleTextAttributes = [.foregroundColor: ink]
        scrollEdge.largeTitleTextAttributes = [.foregroundColor: ink]

        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithDefaultBackground()
        scrolled.backgroundEffect = UIBlurEffect(style: .systemThinMaterialLight)
        scrolled.backgroundColor = UIColor(red: 0.97, green: 0.98, blue: 0.99, alpha: 0.72)
        scrolled.shadowColor = .clear
        scrolled.titleTextAttributes = [.foregroundColor: ink]
        scrolled.largeTitleTextAttributes = [.foregroundColor: ink]

        let bar = UINavigationBar.appearance()
        bar.standardAppearance = scrolled
        bar.compactAppearance = scrolled
        bar.scrollEdgeAppearance = scrollEdge
        bar.tintColor = UIColor(red: 0.0, green: 0.443, blue: 0.925, alpha: 1)
    }

    var body: some Scene {
        WindowGroup {
            RootView(coordinator: coordinator)
                .onChange(of: scenePhase) { _, phase in
                    coordinator.handle(scenePhase: phase)
                }
                .onOpenURL { _ in
                    coordinator.handleDeepLink()
                }
        }
    }
}