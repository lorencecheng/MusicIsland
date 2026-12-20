//
//  LyricsLiveActivityBundle.swift
//  MusicIsland · Live Activity Widget Extension
//
//  Widget Bundle 入口：只挂载本工程唯一的 Live Activity。
//

import SwiftUI
import WidgetKit

@main
struct LyricsLiveActivityBundle: WidgetBundle {

    @WidgetBundleBuilder
    var body: some Widget {
        LyricsLiveActivity()
    }
}