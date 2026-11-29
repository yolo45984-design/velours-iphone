import Foundation
import AVFoundation
import Accelerate
import SwiftUI

// MARK: - Analyse du morceau (AudioTimeline + FrequencyAnalyzer de Velours PC)

struct MusicFrame {
    var level: Double = 0
    var bass: Double = 0
    var attack: Double = 0
    var attackID: Int = -1
    var bands: [Double]? = nil
}

/// Spectre en 32 bandes (40 Hz → 16 kHz) : FFT de Hann sur 2048 échantillons, toutes les 1024.
/// Les puissances des canaux s'additionnent après la transformée : deux canaux en opposition ne s'annulent pas.
final class SpectrumAnalyzer {
    static let size = 2048, hop = 1024, bandCount = 32
    private let rate: Double
    private let channels: Int
    private var samples: [[Float]]
    private var window: [Float]
    private var lower = [Int](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var upper = [Int](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var ordered = [Float](repeating: 0, count: SpectrumAnalyzer.size)
    private var realPart = [Float](repeating: 0, count: SpectrumAnalyzer.size / 2)
    private var imaginaryPart = [Float](repeating: 0, count: SpectrumAnalyzer.size / 2)
    private var power = [Float](repeating: 0, count: SpectrumAnalyzer.size / 2)
    private var cursor = 0
    private var count: Int64 = 0
    private let setup: FFTSetup

    init?(rate: Double, channels: Int) {
        guard let created = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2)) else { return nil }
        setup = created
        self.rate = rate
        self.channels = channels
        let size = SpectrumAnalyzer.size
        samples = Array(repeating: [Float](repeating: 0, count: size), count: channels)
        window = (0..<size).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(size - 1))) }
        let maximum = min(16000, rate * 0.46)
        let bands = SpectrumAnalyzer.bandCount
        for band in 0..<bands {
            let low = 40 * pow(maximum / 40, Double(band) / Double(bands))
            let high = 40 * pow(maximum / 40, Double(band + 1) / Double(bands))
            lower[band] = max(1, Int(floor(low * Double(size) / rate)))
            upper[band] = min(size / 2, max(lower[band] + 1, Int(ceil(high * Double(size) / rate))))
        }
    }

    deinit { vDSP_destroy_fftsetup(setup) }

    /// Ajoute un échantillon par canal ; renvoie un spectre toutes les 1024 positions.
    func push(_ values: UnsafeMutablePointer<Double>, time: Double) -> (Double, [Float])? {
        let size = SpectrumAnalyzer.size
        for c in 0..<channels { samples[c][cursor] = Float(values[c]) }
        cursor = (cursor + 1) % size
        count += 1
        if count < Int64(size) || count % Int64(SpectrumAnalyzer.hop) != 0 { return nil }
        for i in 0..<power.count { power[i] = 0 }
        let half = size / 2
        for c in 0..<channels {
            for i in 0..<size { ordered[i] = samples[c][(cursor + i) % size] * window[i] }
            realPart.withUnsafeMutableBufferPointer { realBuffer in
                imaginaryPart.withUnsafeMutableBufferPointer { imaginaryBuffer in
                    guard let realBase = realBuffer.baseAddress, let imaginaryBase = imaginaryBuffer.baseAddress else { return }
                    var split = DSPSplitComplex(realp: realBase, imagp: imaginaryBase)
                    ordered.withUnsafeBufferPointer { input in
                        guard let base = input.baseAddress else { return }
                        base.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
                            vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, 11, FFTDirection(FFT_FORWARD))
                    for i in 1..<half {
                        let re = realBase[i], im = imaginaryBase[i]
                        power[i] += re * re + im * im
                    }
                }
            }
        }
        var bands = [Float](repeating: 0, count: SpectrumAnalyzer.bandCount)
        for b in 0..<SpectrumAnalyzer.bandCount {
            var sum: Float = 0
            for i in lower[b]..<upper[b] { sum += power[i] }
            let width = Float(channels * max(1, upper[b] - lower[b]))
            bands[b] = sqrt(sum / width) / Float(size)
        }
        return (max(0, time - Double(size / 2) / rate), bands)
    }
}

/// Analyse un fichier local sans le rejouer : énergie, basses et attaques par tranches de 10 ms,
/// et spectre en 32 bandes. Lecture à la position réelle du lecteur.
final class AudioTimeline: @unchecked Sendable {
    let path: String
    private let lock = NSLock()
    private var energies: [Double] = []
    private var basses: [Double] = []
    private var attacks: [Double] = []
    private var spectrumTimes: [Double] = []
    private var spectra: [[Float]] = []
    private var bandReference = [Double](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private var spectrumReference = 0.00001
    private var energyReference = 0.00001
    private var bassReference = 0.00001
    private var cancelledFlag = false
    private var failureText: String? = nil

    init(path: String) {
        self.path = path
        DispatchQueue.global(qos: .utility).async { [weak self] in self?.decode() }
    }

    var failure: String? { lock.lock(); defer { lock.unlock() }; return failureText }
    private var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelledFlag }
    func cancel() { lock.lock(); cancelledFlag = true; lock.unlock() }

    func read(_ seconds: Double, sensitivity: Double, previous: Double) -> MusicFrame? {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        let index = Int(min(Double(Int32.max - 1), seconds * 100))
        lock.lock(); defer { lock.unlock() }
        guard index < energies.count else { return nil }
        var frame = MusicFrame()
        let energy = min(1, energies[index] / max(0.00001, energyReference))
        let bass = min(1, basses[index] / max(0.00001, bassReference))
        // Compression modérée : la dynamique reste visible même sur une musique forte.
        frame.bass = min(1, sqrt(bass) * sensitivity)
        frame.level = min(1, (sqrt(bass) * 0.72 + sqrt(energy) * 0.28) * sensitivity)
        // Une courte fenêtre passée : un rafraîchissement d'écran ne peut pas sauter une attaque de 10 ms.
        var first = max(0, index - 3)
        if previous >= 0 && previous < seconds { first = max(0, min(first, max(index - 12, Int(previous * 100)))) }
        for i in first...index where attacks[i] > frame.attack {
            frame.attack = attacks[i]
            frame.attackID = i
        }
        if !spectra.isEmpty {
            var left = 0, right = spectra.count - 1
            while left < right {
                let middle = (left + right + 1) / 2
                if spectrumTimes[middle] <= seconds { left = middle } else { right = middle - 1 }
            }
            let a = spectra[left], b = spectra[min(spectra.count - 1, left + 1)]
            let ta = spectrumTimes[left], tb = spectrumTimes[min(spectra.count - 1, left + 1)]
            let fraction = tb <= ta ? 0 : max(0, min(1, (seconds - ta) / (tb - ta)))
            var bands = [Double](repeating: 0, count: SpectrumAnalyzer.bandCount)
            for band in 0..<bands.count {
                let amplitude = Double(a[band]) + (Double(b[band]) - Double(a[band])) * fraction
                let reference = max(0.000001, max(spectrumReference * 0.15, bandReference[band]))
                let db = 20 * log10(max(0.00000001, amplitude) / reference)
                bands[band] = max(0, min(1, (db + 48) / 48)) * min(1.5, sensitivity)
            }
            frame.bands = bands
        }
        return frame
    }

    private func addBin(_ index: Int, energy: Double, bass: Double, attack: Double) {
        guard index >= 0, index <= 4_320_000 else { return }
        lock.lock(); defer { lock.unlock() }
        while energies.count < index { energies.append(0); basses.append(0); attacks.append(0) }
        if energies.count == index {
            energies.append(energy); basses.append(bass); attacks.append(attack)
        } else {
            energies[index] = energy; basses[index] = bass; attacks[index] = attack
        }
        energyReference = max(energyReference, energy)
        bassReference = max(bassReference, bass)
    }

    private func addSpectrum(_ time: Double, _ bands: [Float]) {
        lock.lock(); defer { lock.unlock() }
        spectrumTimes.append(time)
        spectra.append(bands)
        for i in 0..<bands.count {
            bandReference[i] = max(bandReference[i], Double(bands[i]))
            spectrumReference = max(spectrumReference, Double(bands[i]))
        }
    }

    private func normalize() {
        lock.lock(); defer { lock.unlock() }
        let energy = energies.filter { $0 > 0.00001 }.sorted()
        let bass = basses.filter { $0 > 0.00001 }.sorted()
        if !energy.isEmpty { energyReference = max(0.00001, energy[Int(Double(energy.count - 1) * 0.94)]) }
        if !bass.isEmpty { bassReference = max(0.00001, bass[Int(Double(bass.count - 1) * 0.94)]) }
        for band in 0..<bandReference.count {
            let levels = spectra.map { Double($0[band]) }.filter { $0 > 0.000001 }.sorted()
            if !levels.isEmpty { bandReference[band] = levels[Int(Double(levels.count - 1) * 0.96)] }
        }
    }

    private func decode() {
        do {
            let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
            let format = file.processingFormat
            let rate = format.sampleRate
            let channels = Int(format.channelCount)
            guard rate >= 8000, rate <= 384000, channels >= 1, channels <= 8 else { throw CocoaError(.fileReadCorruptFile) }
            let chunk: AVAudioFrameCount = 32768
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk),
                  let analyzer = SpectrumAnalyzer(rate: rate, channels: channels) else { throw CocoaError(.fileReadUnknown) }
            let coefficient = 1 - exp(-2 * Double.pi * 160 / rate)
            var low = [Double](repeating: 0, count: channels)
            var low2 = [Double](repeating: 0, count: channels)
            let values = UnsafeMutablePointer<Double>.allocate(capacity: channels)
            defer { values.deallocate() }
            var currentBin = -1, inBin = 0, lastAttack = -100
            var energySum = 0.0, bassSum = 0.0, previousEnergy = 0.00001, previousBass = 0.00001, meanFlux = 0.0
            var position: Int64 = 0
            while !cancelled && file.framePosition < file.length {
                try file.read(into: buffer, frameCount: chunk)
                let count = Int(buffer.frameLength)
                if count == 0 { break }
                guard let data = buffer.floatChannelData else { break }
                for f in 0..<count {
                    let time = Double(position + Int64(f)) / rate
                    let binIndex = Int(floor(time * 100 + 0.00001))
                    if currentBin != binIndex && inBin > 0 {
                        let rms = sqrt(energySum / Double(inBin)), bassRms = sqrt(bassSum / Double(inBin))
                        let flux = 0.78 * max(0, log((bassRms + 0.00002) / (previousBass + 0.00002))) + 0.22 * max(0, log((rms + 0.00002) / (previousEnergy + 0.00002)))
                        var attack = 0.0
                        if rms > 0.00008 && flux > meanFlux * 1.65 + 0.045 && currentBin - lastAttack >= 12 {
                            attack = max(0.45, min(1, flux * 1.8))
                            lastAttack = currentBin
                        }
                        meanFlux += (flux - meanFlux) * 0.035
                        previousEnergy = rms
                        previousBass = bassRms
                        addBin(currentBin, energy: rms, bass: bassRms, attack: attack)
                        inBin = 0; energySum = 0; bassSum = 0
                    }
                    currentBin = binIndex
                    var energy = 0.0, bassEnergy = 0.0
                    for c in 0..<channels {
                        let value = Double(data[c][f])
                        values[c] = value
                        low[c] += coefficient * (value - low[c])
                        low2[c] += coefficient * (low[c] - low2[c])
                        energy += value * value
                        bassEnergy += low2[c] * low2[c]
                    }
                    energySum += energy / Double(channels)
                    bassSum += bassEnergy / Double(channels)
                    inBin += 1
                    if let spectrum = analyzer.push(values, time: time) { addSpectrum(spectrum.0, spectrum.1) }
                }
                position += Int64(count)
            }
            if !cancelled {
                if inBin > 0 { addBin(currentBin, energy: sqrt(energySum / Double(inBin)), bass: sqrt(bassSum / Double(inBin)), attack: 0) }
                normalize()
            }
        } catch {
            lock.lock()
            failureText = error.localizedDescription
            lock.unlock()
        }
    }
}

/// Montée rapide, descente douce (PulseEnvelope de Velours PC).
struct PulseEnvelope {
    var level = 0.0
    var accent = 0.0
    var beats = 0
    private var previousAttack = -1

    mutating func reset() { level = 0; accent = 0; previousAttack = -1 }

    mutating func update(_ frame: MusicFrame, active: Bool, seconds: Double) {
        let s = max(0.001, min(0.15, seconds))
        let target = active ? max(0, min(1, frame.level)) : 0
        let beat = active && frame.attackID >= 0 && frame.attackID != previousAttack && frame.attack > 0
        if beat { previousAttack = frame.attackID; accent = max(0.7, frame.attack); beats += 1 }
        level += (target - level) * (1 - exp(-s / (target > level ? 0.008 : 0.085)))
        accent *= exp(-s / 0.115)
    }
}

// MARK: - Éclipse en fond

/// Image figée de l'éclipse pour un rafraîchissement d'écran.
struct EclipseSnapshot {
    var fade: Double = 0
    var level: Double = 0
    var accent: Double = 0
    var strength: Double = 0.78
    var bars: [Double] = Array(repeating: 0, count: SpectrumAnalyzer.bandCount)
    var primary = RGB(hex: 0x708090)
    var secondary = RGB(0.5, 0.5, 0.5)
    var phase: Double = 0
}

/// Moteur partagé par tous les écrans : une seule analyse et un seul état d'animation.
@MainActor
final class EclipseEngine: ObservableObject {
    private var timeline: AudioTimeline? = nil
    private var envelope = PulseEnvelope()
    private var bars = [Double](repeating: 0, count: SpectrumAnalyzer.bandCount)
    private(set) var fade = 0.0
    private var primary = RGB(hex: 0x708090)
    private var secondary = RGB(0.5, 0.5, 0.5)
    private var lastStep: Date? = nil
    private var lastPosition = -1.0
    private let born = Date()
    private var snapshotCache = EclipseSnapshot()
    private(set) var status = "En pause"

    func needsFrames(enabled: Bool, playing: Bool) -> Bool { (enabled && playing) || fade > 0.001 }

    func snapshot(at date: Date, enabled: Bool, playing: Bool, path: String?, position: Double, settings: AppSettings, colors: (RGB, RGB)) -> EclipseSnapshot {
        if let last = lastStep, abs(date.timeIntervalSince(last)) < 0.002 { return snapshotCache }
        let dt = max(0.001, min(0.1, lastStep.map { date.timeIntervalSince($0) } ?? 0.016))
        lastStep = date
        let visible = enabled && playing
        let reactive = visible && settings.eclipsePulse
        let wasVisible = fade > 0
        fade += ((visible ? 1 : 0) - fade) * (1 - exp(-dt / (visible ? 0.22 : 0.12)))
        if !visible && fade < 0.005 {
            fade = 0
            if !enabled { timeline?.cancel(); timeline = nil }
            for i in bars.indices { bars[i] = 0 }
            envelope.reset()
            status = !playing ? "En pause" : "Fond désactivé"
            snapshotCache = EclipseSnapshot()
            if wasVisible { Task { @MainActor [weak self] in self?.objectWillChange.send() } }
            return snapshotCache
        }
        if visible && (timeline == nil || timeline?.path != path) {
            timeline?.cancel()
            timeline = path.map { AudioTimeline(path: $0) }
            envelope.reset()
            for i in bars.indices { bars[i] = 0 }
            lastPosition = -1
        }
        let blend = 1 - exp(-dt / 0.45)
        primary = primary.mix(colors.0, blend)
        secondary = secondary.mix(colors.1, blend)
        let playTime = position
        var previousPlayTime = lastPosition
        if lastPosition >= 0 && abs(playTime - lastPosition - (playing ? dt : 0)) > 0.18 {
            envelope.reset()
            for i in bars.indices { bars[i] = 0 }
            previousPlayTime = -1
        }
        lastPosition = playTime
        let delay = settings.eclipseDelayMs / 1000
        let frame = timeline?.read(max(0, playTime - delay), sensitivity: settings.eclipseSensitivity,
                                   previous: previousPlayTime < 0 ? -1 : max(0, previousPlayTime - delay))
        envelope.update(frame ?? MusicFrame(), active: reactive && frame != nil, seconds: dt)
        for i in bars.indices {
            var target = 0.0
            if reactive, let bands = frame?.bands { target = pow(max(0, min(1, bands[i])), 1.2) }
            bars[i] += (target - bars[i]) * (1 - exp(-dt / (target > bars[i] ? 0.045 : 0.19)))
        }
        if !playing { status = "En pause" }
        else if !enabled { status = "Fond désactivé" }
        else if !settings.eclipsePulse { status = "Éclipse sans réaction audio" }
        else if frame != nil { status = "Barres synchronisées au spectre du morceau" }
        else if timeline != nil && timeline?.failure == nil { status = "Analyse des fréquences…" }
        else { status = "Analyse de ce format indisponible" }
        snapshotCache = EclipseSnapshot(fade: fade, level: envelope.level, accent: envelope.accent,
                                        strength: max(0, min(1, settings.eclipseIntensity)), bars: bars,
                                        primary: primary, secondary: secondary, phase: date.timeIntervalSince(born) * 0.065)
        return snapshotCache
    }
}

/// Dessin de l'éclipse : halo, 64 barres arrondies (32 bandes en miroir), lune sombre et nuages lents.
enum EclipseRenderer {
    static func circle(_ center: CGPoint, _ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    static func glow(_ color: RGB, _ alpha: Double, _ inner: Double) -> Gradient {
        Gradient(stops: [
            .init(color: color.alpha(alpha), location: 0),
            .init(color: color.alpha(alpha), location: max(0, min(0.999, inner))),
            .init(color: color.alpha(0), location: 1)
        ])
    }

    static func draw(_ s: EclipseSnapshot, in context: inout GraphicsContext, center: CGPoint, radius r: CGFloat) {
        guard s.fade > 0.001, r > 1 else { return }
        var c = context
        c.opacity = s.fade
        let strength = s.strength
        let level = s.level * strength, kick = s.accent * strength * 0.22
        let cx = center.x, cy = center.y

        let halo = r * CGFloat(1.8 + level * 0.07 + kick * 0.12)
        var stretched = c
        stretched.translateBy(x: cx, y: cy)
        stretched.scaleBy(x: 1.2, y: 1)
        stretched.fill(circle(.zero, halo), with: .radialGradient(glow(s.primary, 0.15 + level * 0.07, 0.28), center: .zero, startRadius: 0, endRadius: halo))
        c.fill(circle(center, r * 1.36), with: .radialGradient(glow(s.secondary, 0.17 + level * 0.09, 0.55), center: center, startRadius: 0, endRadius: r * 1.36))
        let outline = s.primary.mix(s.secondary, 0.35)
        c.stroke(circle(center, r * 1.015), with: .color(outline.alpha(0.34 + level * 0.18)), lineWidth: CGFloat(1.2 + kick * 2))

        let hazeWidth = max(9, r * 0.047), barWidth = max(4.4, r * 0.028)
        for i in 0..<64 {
            let band = i < 32 ? i : 63 - i
            let value = s.bars[band]
            let angle = -Double.pi / 2 + Double(i) * Double.pi * 2 / 64
            let start = r * 1.055
            let length = 3 + CGFloat(pow(value, 1.12)) * r * 0.43 * CGFloat(strength)
            let colour = s.primary.mix(s.secondary, (sin(angle) + 1) * 0.5)
            let a = CGPoint(x: cx + CGFloat(cos(angle)) * start, y: cy + CGFloat(sin(angle)) * start)
            let b = CGPoint(x: cx + CGFloat(cos(angle)) * (start + length), y: cy + CGFloat(sin(angle)) * (start + length))
            var line = Path()
            line.move(to: a)
            line.addLine(to: b)
            c.stroke(line, with: .color(colour.alpha(0.06 + value * 0.09)), style: StrokeStyle(lineWidth: hazeWidth, lineCap: .round))
            c.stroke(line, with: .color(colour.alpha(0.18 + value * 0.57)), style: StrokeStyle(lineWidth: barWidth, lineCap: .round))
        }
        c.fill(circle(center, r * 1.055), with: .radialGradient(glow(s.primary, 0.34 + level * 0.11 + kick * 0.1, 0.79), center: center, startRadius: 0, endRadius: r * 1.055))

        var moon = c
        moon.clip(to: circle(center, r))
        let surface = Gradient(stops: [
            .init(color: RGB(11.0 / 255, 13.0 / 255, 18.0 / 255).mix(s.primary, 0.07).color, location: 0),
            .init(color: RGB(6.0 / 255, 8.0 / 255, 12.0 / 255).color, location: 0.53),
            .init(color: RGB(2.0 / 255, 3.0 / 255, 6.0 / 255).color, location: 1)
        ])
        let surfaceCenter = CGPoint(x: cx - r + 2 * r * 0.34, y: cy - r + 2 * r * 0.26)
        moon.fill(circle(center, r), with: .radialGradient(surface, center: surfaceCenter, startRadius: 0, endRadius: 2 * r * 0.93))
        // Nuages très sombres et lents : de la profondeur sans éclair ni texte masqué.
        let cloudColor = s.primary.mix(RGB(30.0 / 255, 35.0 / 255, 45.0 / 255), 0.85)
        for cloud in 0..<5 {
            let angle = Double(cloud) * 1.61 + s.phase * (cloud % 2 == 0 ? 1 : -0.65)
            let spread = r * CGFloat(0.20 + 0.035 * Double(cloud))
            let point = CGPoint(x: cx + CGFloat(cos(angle)) * r * 0.35, y: cy + CGFloat(sin(angle * 0.8)) * r * 0.32)
            var shadow = moon
            shadow.translateBy(x: point.x, y: point.y)
            shadow.scaleBy(x: 1.8, y: 0.65)
            shadow.fill(circle(.zero, spread), with: .radialGradient(glow(cloudColor, 0.06, 0), center: .zero, startRadius: 0, endRadius: spread))
        }
        let reflection = Gradient(stops: [
            .init(color: RGB(160.0 / 255, 175.0 / 255, 195.0 / 255).alpha(12.0 / 255), location: 0),
            .init(color: .clear, location: 0.72)
        ])
        moon.fill(circle(center, r), with: .radialGradient(reflection, center: CGPoint(x: cx - r + 2 * r * 0.20, y: cy - r + 2 * r * 0.15), startRadius: 0, endRadius: 2 * r * 0.85))

        c.stroke(circle(center, r), with: .color(s.primary.mix(.white, 0.12).alpha(0.48 + level * 0.16 + kick * 0.2)), lineWidth: CGFloat(1.7 + kick * 1.8))
        let flare = CGPoint(x: cx + CGFloat(cos(-0.5)) * r, y: cy + CGFloat(sin(-0.5)) * r)
        var flareContext = c
        flareContext.translateBy(x: flare.x, y: flare.y)
        flareContext.scaleBy(x: 1, y: 0.45)
        flareContext.fill(circle(.zero, r * 0.10), with: .radialGradient(glow(s.primary, 0.34 + kick * 0.2, 0), center: .zero, startRadius: 0, endRadius: r * 0.10))
    }
}

/// Où placer l'éclipse dans un écran.
enum EclipsePlacement {
    case page                                  // fond des pages : centrée, en haut
    case around(CGPoint, CGFloat)              // autour d'un élément (la platine)

    func resolve(_ size: CGSize) -> (CGPoint, CGFloat) {
        switch self {
        case .page:
            let radius = min(size.width * 0.33, size.height * 0.2)
            return (CGPoint(x: size.width / 2, y: size.height * 0.38), radius)
        case .around(let center, let radius):
            return (center, radius)
        }
    }
}

/// Couche « Éclipse en fond » : suit la musique, prend les couleurs de la pochette.
struct EclipseLayer: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var eclipse: EclipseEngine
    var placement: EclipsePlacement = .page
    var dim: Double = 1

    var body: some View {
        let settings = store.settings
        let theme = store.theme
        let playing = player.isPlaying && !player.isClipActive
        let enabled = settings.eclipseBackground
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !eclipse.needsFrames(enabled: enabled, playing: playing))) { timeline in
            let snapshot = eclipse.snapshot(at: timeline.date, enabled: enabled, playing: playing, path: player.currentFilePath,
                                            position: player.musicPosition(), settings: settings,
                                            colors: (theme.lightMain, theme.lightSecondary))
            Canvas { context, size in
                let place = placement.resolve(size)
                var layer = context
                layer.opacity = dim
                EclipseRenderer.draw(snapshot, in: &layer, center: place.0, radius: place.1)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Fond complet d'une page : couleur de fond, lumières de la pochette et éclipse.
struct VeloursBackdrop: View {
    @EnvironmentObject var store: LibraryStore
    var eclipse: Bool = true

    var body: some View {
        let theme = store.theme
        let settings = store.settings
        let intensity = max(0, min(1, settings.lightIntensity))
        let active = settings.coverAmbience && store.ambient != nil
        ZStack {
            theme.background
            // « La couleur de votre musique » : deux halos aux couleurs de la pochette.
            RadialGradient(colors: [theme.lightMain.alpha(0.5), theme.lightMain.alpha(0)], center: UnitPoint(x: 0.40, y: 0.08), startRadius: 0, endRadius: 520)
                .opacity(active ? intensity * 0.78 : 0)
            RadialGradient(colors: [theme.lightSecondary.alpha(0.32), theme.lightSecondary.alpha(0)], center: UnitPoint(x: 0.91, y: 0.82), startRadius: 0, endRadius: 480)
                .opacity(active ? intensity * 0.78 : 0)
            if eclipse && settings.eclipseBackground {
                EclipseLayer(placement: .page, dim: 0.72)
            }
        }
        .ignoresSafeArea()
    }
}
