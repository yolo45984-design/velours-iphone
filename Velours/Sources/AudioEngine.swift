import AVFoundation

/// Lecture audio avec égaliseur 10 bandes + renfort de basses (comme Velours PC).
/// AVAudioEngine : lecteur -> égaliseur -> sortie.
final class AudioEngine {
    let engine = AVAudioEngine()
    let node = AVAudioPlayerNode()
    let eq = AVAudioUnitEQ(numberOfBands: 11)
    static let frequencies: [Float] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    private(set) var file: AVAudioFile?
    private var connectedFormat: AVAudioFormat?
    private var startFrame: AVAudioFramePosition = 0
    private var token = 0
    private var pausedTime: Double = 0
    private var lastKnownTime: Double = 0
    private var scheduled = false

    /// Appelé sur le fil principal quand le morceau se termine.
    var onFinished: (() -> Void)?

    init() {
        engine.attach(node)
        engine.attach(eq)
        let bass = eq.bands[0]
        bass.filterType = .lowShelf
        bass.frequency = 110
        bass.bandwidth = 1
        bass.gain = 0
        bass.bypass = false
        for (i, frequency) in AudioEngine.frequencies.enumerated() {
            let band = eq.bands[i + 1]
            band.filterType = .parametric
            band.frequency = frequency
            band.bandwidth = 1
            band.gain = 0
            band.bypass = false
        }
        engine.connect(eq, to: engine.mainMixerNode, format: nil)
    }

    var duration: Double {
        guard let file = file else { return 0 }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    var isPlaying: Bool { node.isPlaying }

    func position() -> Double {
        guard let file = file else { return 0 }
        if node.isPlaying, let nodeTime = node.lastRenderTime, let playerTime = node.playerTime(forNodeTime: nodeTime) {
            let seconds = Double(startFrame + playerTime.sampleTime) / file.processingFormat.sampleRate
            lastKnownTime = max(0, min(duration, seconds))
            return lastKnownTime
        }
        return pausedTime
    }

    func load(_ url: URL) throws {
        token += 1
        node.stop()
        scheduled = false
        let newFile = try AVAudioFile(forReading: url)
        let format = newFile.processingFormat
        if connectedFormat == nil || !(connectedFormat!.isEqual(format)) {
            let wasRunning = engine.isRunning
            if wasRunning { engine.stop() }
            engine.disconnectNodeOutput(node)
            engine.connect(node, to: eq, format: format)
            connectedFormat = format
        }
        file = newFile
        startFrame = 0
        pausedTime = 0
        lastKnownTime = 0
    }

    func unload() {
        token += 1
        node.stop()
        scheduled = false
        file = nil
        pausedTime = 0
        lastKnownTime = 0
    }

    private func startEngine() throws {
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
    }

    /// Lance la lecture à partir de `seconds`.
    func play(from seconds: Double) throws {
        guard file != nil else { return }
        try startEngine()
        schedule(from: seconds)
        node.play()
    }

    /// Reprend là où la lecture s'était arrêtée.
    func resume() throws {
        guard file != nil else { return }
        try startEngine()
        if !scheduled { schedule(from: pausedTime) }
        node.play()
    }

    func pause() {
        pausedTime = position()
        node.pause()
    }

    func seek(to seconds: Double) {
        guard file != nil else { return }
        let wasPlaying = node.isPlaying
        schedule(from: seconds)
        if wasPlaying {
            do { try startEngine(); node.play() } catch { }
        }
    }

    /// Après une interruption ou un changement de sortie audio, le lecteur sera reprogrammé.
    func invalidate() {
        pausedTime = max(pausedTime, lastKnownTime)
        token += 1
        node.stop()
        scheduled = false
    }

    private func schedule(from seconds: Double) {
        guard let file = file else { return }
        token += 1
        let current = token
        node.stop()
        let rate = file.processingFormat.sampleRate
        let frame = AVAudioFramePosition(max(0, min(seconds, duration)) * rate)
        startFrame = min(frame, file.length)
        pausedTime = Double(startFrame) / rate
        lastKnownTime = pausedTime
        let remaining = file.length - startFrame
        scheduled = true
        guard remaining > 0 else {
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.token == current else { return }
                self.scheduled = false
                self.onFinished?()
            }
            return
        }
        node.scheduleSegment(file, startingFrame: startFrame, frameCount: AVAudioFrameCount(remaining), at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self = self, self.token == current else { return }
                self.scheduled = false
                self.pausedTime = self.duration
                self.onFinished?()
            }
        }
    }

    func apply(_ settings: EqualizerSettings) {
        eq.bypass = !settings.enabled
        eq.globalGain = Float(max(-12, min(6, settings.preamp)))
        eq.bands[0].gain = Float(max(0, min(12, settings.bass)))
        for i in 0..<10 {
            let gain = i < settings.bands.count ? settings.bands[i] : 0
            eq.bands[i + 1].gain = Float(max(-12, min(12, gain)))
        }
    }
}
