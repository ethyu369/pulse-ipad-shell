import Foundation
import AVFoundation

/// Ultra-low-latency (<5ms) polyphonic native hitsound engine backed by AVAudioEngine.
/// Receives PULSE's 24kHz Int16 PCM bank once from JS so native hitsounds match every skin identically.
final class NativeHitsoundEngine {
    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var nextVoice: Int = 0
    private var configuredFormat: AVAudioFormat?
    private let voiceCount = 8
    private var observersRegistered = false

    init() {
        registerSessionObservers()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        engine.stop()
    }

    private func registerSessionObservers() {
        guard !observersRegistered else { return }
        observersRegistered = true
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(handleAudioInterruption(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        nc.addObserver(self, selector: #selector(handleRouteChange(_:)), name: AVAudioSession.routeChangeNotification, object: nil)
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeVal = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
        if type == .ended {
            restartEngineIfNeeded()
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        restartEngineIfNeeded()
    }

    private func restartEngineIfNeeded() {
        guard !players.isEmpty else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setPreferredIOBufferDuration(0.005)
        try? session.setActive(true)
        if !engine.isRunning {
            engine.prepare()
            try? engine.start()
        }
    }

    func loadSamples(sampleRate: Double, pcmBase64: String, manifest: [String: [Int]]) -> Bool {
        guard sampleRate >= 8000 && sampleRate <= 96000,
              let rawData = Data(base64Encoded: pcmBase64, options: .ignoreUnknownCharacters),
              rawData.count >= 2,
              let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            return false
        }

        let totalSamples = rawData.count / 2
        var decoded: [String: AVAudioPCMBuffer] = [:]
        decoded.reserveCapacity(manifest.count)

        rawData.withUnsafeBytes { rawBuf in
            let int16Ptr = rawBuf.bindMemory(to: Int16.self)
            for (key, pair) in manifest {
                guard pair.count >= 2 else { continue }
                let offset = pair[0]
                let length = pair[1]
                guard offset >= 0, length > 0, offset + length <= totalSamples else { continue }
                guard let pcmBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(length)) else { continue }
                pcmBuf.frameLength = AVAudioFrameCount(length)
                if let ch0 = pcmBuf.floatChannelData?[0] {
                    for i in 0..<length {
                        let s = Int16(littleEndian: int16Ptr[offset + i])
                        ch0[i] = Float(s) / 32768.0
                    }
                    decoded[key] = pcmBuf
                }
            }
        }

        guard !decoded.isEmpty else { return false }
        self.buffers = decoded

        if configuredFormat == nil || configuredFormat?.sampleRate != format.sampleRate {
            engine.stop()
            for p in players {
                engine.detach(p)
            }
            players.removeAll(keepingCapacity: true)

            for _ in 0..<voiceCount {
                let node = AVAudioPlayerNode()
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: format)
                players.append(node)
            }
            configuredFormat = format
        }

        restartEngineIfNeeded()
        return engine.isRunning
    }

    func play(key: String, gain: Float) {
        guard let buf = buffers[key], !players.isEmpty else { return }
        if !engine.isRunning {
            restartEngineIfNeeded()
            guard engine.isRunning else { return }
        }
        let player = players[nextVoice]
        nextVoice = (nextVoice + 1) % players.count
        player.volume = max(0.0, min(1.5, gain))
        player.scheduleBuffer(buf, at: nil, options: .interrupts, completionHandler: nil)
        if !player.isPlaying {
            player.play()
        }
    }
}
