//
//  ThemeGalleryView.swift
//  MusicIsland · 主 App
//
//  v1.4：双主题下线，风格画廊取消；本文件保留文件名（pbxproj 引用不变），
//  只提供主界面「外观 · 苹果白色玻璃」信息行右侧的小样 AppearanceSwatch。
//  小样是内容层里的静态示意图（不是玻璃），用浅底 + 暖/冷光晕 + 三条白色歌词条表达唯一主题。
//

import SwiftUI

struct AppearanceSwatch: View {

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.96, green: 0.97, blue: 0.99),
                    Color(red: 0.90, green: 0.93, blue: 0.97)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [Color(red: 1.0, green: 0.80, blue: 0.50).opacity(0.65), Color.clear],
                center: .topTrailing,
                startRadius: 0,
                endRadius: 34
            )
            RadialGradient(
                colors: [Color(red: 0.50, green: 0.70, blue: 1.0).opacity(0.55), Color.clear],
                center: .bottomLeading,
                startRadius: 0,
                endRadius: 36
            )
            VStack(alignment: .center, spacing: 3) {
                Capsule()
                    .fill(Color.white.opacity(0.96))
                    .frame(width: 26, height: 4.5)
                Capsule()
                    .fill(Color.white.opacity(0.98))
                    .frame(width: 34, height: 6.5)
                Capsule()
                    .fill(Color.white.opacity(0.96))
                    .frame(width: 22, height: 4.5)
            }
        }
        .frame(width: 56, height: 34)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(AppPalette.ink.opacity(0.10), lineWidth: 0.5)
        )
    }
}