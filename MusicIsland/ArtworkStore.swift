//
//  ArtworkStore.swift
//  MusicIsland · 主 App
//
//  封面落盘：Widget 侧不允许发网络请求，因此 App 把封面 JPEG 写入 App Group 容器，
//  ContentState 只传文件名（见 LyricsActivityAttributes.artworkFileName）。
//  容器内同一时刻只保留当前曲目封面，旧文件随存随清，避免容器无限膨胀。
//

import Foundation
import UIKit
import CryptoKit

enum ArtworkStore {

    /// 把封面数据写入容器，返回 Widget 可直接读取的文件名；写入失败返回 nil。
    @discardableResult
    static func save(jpegData: Data?, trackKey: String) -> String? {
        guard let jpegData, let image = UIImage(data: jpegData) else { return nil }

        // 封面只需要 300pt 以内的缩略图，全尺寸图对灵动岛/锁屏没有额外收益。
        let thumbnail = image.preparingThumbnail(of: CGSize(width: 300, height: 300)) ?? image
        guard let jpeg = thumbnail.jpegData(compressionQuality: 0.85) else { return nil }

        guard let folder = containerURL() else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let fileName = hashedFileName(trackKey)
        let url = folder.appendingPathComponent(fileName)
        do {
            try jpeg.write(to: url, options: .atomic)
            purgeOtherFiles(keeping: fileName, in: folder)
            return fileName
        } catch {
            return nil
        }
    }

    /// 容器内封面目录路径；App Group 未配置时返回 nil。
    static func containerURL() -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: MusicIslandConfig.appGroupID)?
            .appendingPathComponent(MusicIslandConfig.artworkFolder, isDirectory: true)
    }

    /// 生成随 ContentState 下发的超小封面候选（JPEG 原始字节，由大到小）。
    /// 锁屏卡片的渲染进程读不到 App Group 文件时，这份内嵌数据就是两处封面的一致来源。
    /// v1.5 修复：原先固定 1400 字节上限 + 整包 3600 守卫，长歌词（34 行中文 ≈ 2.0KB）下
    /// 1400B 封面 base64 后 1.87KB，整包 ≈3.9KB 必然超限被丢弃 → 锁屏永远占位音符。
    /// 现在交给调用方按剩余预算从候选里挑第一个装得下的（38pt 封面 56–112px 都清晰可用）。
    static func inlineThumbnailCandidates(from data: Data?, maxBytes: Int = 2600) -> [Data] {
        guard let data, let image = UIImage(data: data) else { return [] }
        let steps: [(CGFloat, [CGFloat])] = [
            (112, [0.6, 0.5, 0.42, 0.35, 0.28, 0.22]),
            (96, [0.4, 0.32, 0.24]),
            (72, [0.42, 0.34, 0.26, 0.2]),
            (56, [0.42, 0.34, 0.26]),
            (44, [0.4, 0.3])
        ]
        var result: [Data] = []
        var seen = Set<Int>()
        for (side, qualities) in steps {
            let thumb = image.preparingThumbnail(of: CGSize(width: side, height: side)) ?? image
            for quality in qualities {
                guard let jpeg = thumb.jpegData(compressionQuality: quality), !jpeg.isEmpty else { continue }
                if jpeg.count <= maxBytes, !seen.contains(jpeg.count) {
                    seen.insert(jpeg.count)
                    result.append(jpeg)
                }
            }
        }
        return result
    }

    /// 兼容旧调用：单张缩略图（限制在 maxBytes 内）。
    static func inlineThumbnail(from data: Data?, maxBytes: Int = 1200) -> Data? {
        inlineThumbnailCandidates(from: data, maxBytes: maxBytes).first
    }

    // MARK: - 私有

    private static func hashedFileName(_ trackKey: String) -> String {
        let digest = SHA256.hash(data: Data(trackKey.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(hex).jpg"
    }

    /// 删除目录中除当前封面外的旧文件；清理失败不阻断主流程，下次保存时再收敛。
    private static func purgeOtherFiles(keeping fileName: String, in folder: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else {
            return
        }
        for file in files where file.lastPathComponent != fileName {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
