//
//  BackgroundKeepAlive.swift
//  MusicIsland · 主 App
//
//  后台保活：用一段代码合成的 1 秒静音 PCM 循环播放，把 App 的音频会话保持在
//  .playback 状态，让系统在后台继续给时间片推送歌词窗口。
//
//  硬要求：会话必须带 .mixWithOthers，否则本 App 会抢占音频焦点，掐掉 Apple Music。
//  静音素材不引入二进制资源，全部在内存里合成 WAV 头 + 零采样数据。
//

import AVFoundation
import Foundation

@MainActor
final class BackgroundKeepAlive {

    private static let enabledKey = "musicisland.keepAlive.enabled"

    private let defaults: UserDefaults
    private var player: AVAudioPlayer?
    private nonisolated(unsafe) var observers: [NSObjectProtocol] = []

    /// 是否启用保活；默认开。开关写入持久化，下次启动沿用。
    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledKey)
            syncPlayback()
        }
    }

    /// 当前静音循环是否在播放。
    private(set) var isRunning: Bool = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            Task { @MainActor [weak self] in
                self?.handleInterruption(note)
            }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.player = nil
                self?.isRunning = false
                self?.start()
            }
        })
    }

    deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
    }

    /// 每次 tick 调用：会话/播放器若被系统挂起或中断，立即自愈重启。
    func ensureRunning() {
        guard isEnabled else { return }
        if player?.isPlaying != true || !isRunning {
            start()
        }
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            player?.pause()
            isRunning = false
        case .ended:
            // 中断结束（来电/闹钟/Siri 等）后恢复静音循环，避免保活永久失效。
            start()
        @unknown default:
            break
        }
    }

    /// 开启保活：激活会话并启动静音循环。
    func start() {
        guard isEnabled else { return }
        activateSession()
        playSilence()
    }

    /// 停止保活：停掉循环并释放会话；其他 App 的音频不受影响。
    func stop() {
        player?.stop()
        player = nil
        isRunning = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    // MARK: - 私有

    private func syncPlayback() {
        isEnabled ? start() : stop()
    }

    private func activateSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // .mixWithOthers 是硬要求：与 Apple Music 混路，不抢占音频焦点。
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // 会话激活失败不阻断主流程，下一次 start 会重试。
        }
    }

    private func playSilence() {
        if let player {
            player.play()
            isRunning = true
            return
        }
        guard let url = try? makeSilentWAV() else { return }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            // 全零 PCM 数据本身就是静音；volume 用 1.0 让系统确认音频确实在输出，
            // 避免 volume=0 被系统视作「未发声」而提前挂起后台音频会话。
            player.volume = 1.0
            player.prepareToPlay()
            player.play()
            player.currentTime = 0
            self.player = player
            isRunning = true
        } catch {
            self.player = nil
            isRunning = false
        }
    }

    /// 在 Caches 下生成 1 秒静音 WAV；已存在则直接复用，避免重复合成。
    private func makeSilentWAV() throws -> URL {
        let folder = try FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let url = folder.appendingPathComponent("musicisland-silence.wav")
        if FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        let data = Self.silentWAVData(seconds: 1)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - WAV 合成

    /// 合成单声道 16-bit PCM 静音 WAV：标准 44 字节 RIFF 头 + 全零采样。
    private static func silentWAVData(seconds: Double, sampleRate: Double = 44100, channels: Int = 1) -> Data {
        let frames = Int(seconds * sampleRate)
        let bytesPerSample = 2
        let dataSize = frames * channels * bytesPerSample

        var data = Data()
        appendASCII("RIFF", to: &data)
        appendUInt32(UInt32(36 + dataSize), to: &data)
        appendASCII("WAVE", to: &data)
        appendASCII("fmt ", to: &data)
        appendUInt32(16, to: &data)
        appendUInt16(1, to: &data) // PCM 线性量化
        appendUInt16(UInt16(channels), to: &data)
        appendUInt32(UInt32(sampleRate), to: &data)
        let byteRate = UInt32(sampleRate * Double(channels) * Double(bytesPerSample))
        appendUInt32(byteRate, to: &data)
        appendUInt16(UInt16(channels * bytesPerSample), to: &data)
        appendUInt16(16, to: &data)
        appendASCII("data", to: &data)
        appendUInt32(UInt32(dataSize), to: &data)
        data.append(Data(count: dataSize))
        return data
    }

    private static func appendASCII(_ string: String, to data: inout Data) {
        if let ascii = string.data(using: .ascii) {
            data.append(ascii)
        }
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { buffer in
            data.append(contentsOf: buffer)
        }
    }

    private static func appendUInt16(_ value: UInt16, to data: inout Data) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { buffer in
            data.append(contentsOf: buffer)
        }
    }
}
