import SwiftUI
import UIKit

// MARK: - Platine Velours (VinylView de Velours PC : disque, bras, notes qui flottent)

enum DeckGeometry {
    static let parkedArmAngle = -33.0
    static let recordCenter = CGPoint(x: 143, y: 156)
    static let armPivot = CGPoint(x: 279, y: 43)
    static let needleTip = CGPoint(x: 212, y: 196)
    static let outerGroove = 120.0, innerGroove = 72.0

    static func needle(at angle: Double) -> CGPoint {
        let radians = angle * Double.pi / 180
        let x = Double(needleTip.x - armPivot.x), y = Double(needleTip.y - armPivot.y)
        return CGPoint(x: Double(armPivot.x) + x * cos(radians) - y * sin(radians),
                       y: Double(armPivot.y) + x * sin(radians) + y * cos(radians))
    }

    static func radius(at angle: Double) -> Double {
        let p = needle(at: angle)
        return Double(hypot(p.x - recordCenter.x, p.y - recordCenter.y))
    }

    static func angle(atRadius target: Double) -> Double {
        var low = -30.0, high = 20.0
        for _ in 0..<36 {
            let mid = (low + high) * 0.5
            if radius(at: mid) > target { low = mid } else { high = mid }
        }
        return (low + high) * 0.5
    }

    /// Le bras avance du bord vers le centre au fil du morceau.
    static func grooveAngle(_ progress: Double) -> Double {
        let fraction = progress.isFinite ? max(0, min(1, progress)) : 0
        return angle(atRadius: outerGroove + (innerGroove - outerGroove) * fraction)
    }
}

/// Mouvement du bras : il se pose et se lève comme sur Velours PC (0,62 s, puis l'aiguille descend).
@MainActor
final class DeckMotion: ObservableObject {
    private var onRecord: Bool? = nil
    private var start = Date.distantPast
    private var fromAngle = DeckGeometry.parkedArmAngle
    private var fromLift = -4.0
    private var lastAngle = DeckGeometry.parkedArmAngle
    private var lastLift = -4.0

    func needsFrames(_ playing: Bool, at date: Date) -> Bool {
        if onRecord != playing { return true }
        return date.timeIntervalSince(start) < 0.9
    }

    func arm(at date: Date, onRecord playing: Bool, progress: Double) -> (angle: Double, lift: Double) {
        let target = playing ? DeckGeometry.grooveAngle(progress) : DeckGeometry.parkedArmAngle
        let targetLift = playing ? 0.0 : -4.0
        if onRecord == nil {
            onRecord = playing
            lastAngle = target
            lastLift = targetLift
            return (target, targetLift)
        }
        if onRecord != playing {
            onRecord = playing
            fromAngle = lastAngle
            fromLift = lastLift
            start = date
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 950_000_000)
                self?.objectWillChange.send()
            }
        }
        let t = date.timeIntervalSince(start)
        func ease(_ x: Double) -> Double {
            let p = max(0, min(1, x))
            return p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2
        }
        var angle = target, lift = targetLift
        if t < 0.9 {
            let delay = playing ? 0 : 0.18
            angle = fromAngle + (target - fromAngle) * ease((t - delay) / 0.62)
            let liftDelay = playing ? 0.56 : 0
            lift = fromLift + (targetLift - fromLift) * max(0, min(1, (t - liftDelay) / 0.18))
        }
        lastAngle = angle
        lastLift = lift
        return (angle, lift)
    }
}

/// Tout ce qu'il faut pour dessiner une image de la platine.
struct DeckFrame {
    var rotation: Double
    var armAngle: Double
    var lift: Double
    var onRecord: Bool
    var notes: Bool
    var time: Double
    var primary: RGB
    var secondary: RGB
    var accent: RGB
}

enum VinylRenderer {
    static func ink(_ hex: UInt32, _ opacity: Double = 1) -> Color { Color(hex: hex, opacity: opacity) }

    static func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path { Path(ellipseIn: CGRect(x: x, y: y, width: w, height: h)) }

    static func polygon(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }

    static func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        return path
    }

    static var armPath: Path {
        var path = Path()
        path.move(to: CGPoint(x: 279, y: 43))
        path.addLine(to: CGPoint(x: 277, y: 76))
        path.addQuadCurve(to: CGPoint(x: 263, y: 98), control: CGPoint(x: 276, y: 88))
        path.addLine(to: CGPoint(x: 242, y: 114))
        path.addQuadCurve(to: CGPoint(x: 227, y: 137), control: CGPoint(x: 231, y: 122))
        path.addLine(to: CGPoint(x: 216, y: 175))
        return path
    }

    static func metal(_ primary: RGB) -> Gradient {
        Gradient(stops: [
            .init(color: RGB(230.0 / 255, 234.0 / 255, 240.0 / 255).mix(primary, 0.08).color, location: 0),
            .init(color: RGB(125.0 / 255, 132.0 / 255, 143.0 / 255).mix(primary, 0.10).color, location: 0.45),
            .init(color: RGB(198.0 / 255, 204.0 / 255, 213.0 / 255).mix(primary, 0.10).color, location: 0.7),
            .init(color: RGB(55.0 / 255, 63.0 / 255, 75.0 / 255).mix(primary, 0.12).color, location: 1)
        ])
    }

    static func text(_ value: String, _ size: CGFloat, _ color: Color, weight: Font.Weight = .regular) -> Text {
        Text(value).font(.system(size: size, weight: weight)).foregroundColor(color)
    }

    static func draw(_ f: DeckFrame, cover: UIImage?, in context: inout GraphicsContext, side: CGFloat) {
        let k = side / 340
        let metalBase = RGB(18.0 / 255, 21.0 / 255, 26.0 / 255)
        let pastel = f.primary.mix(.white, 0.55)
        let edge = metalBase.mix(f.primary, 0.42).color
        let darkTint = metalBase.mix(f.primary, 0.18).color

        // Halo aux couleurs de la pochette, derrière la platine.
        context.fill(Path(ellipseIn: CGRect(x: 0, y: 0, width: side, height: side)),
                     with: .radialGradient(Gradient(colors: [f.primary.alpha(0.22), f.primary.alpha(0)]),
                                           center: CGPoint(x: side / 2, y: side / 2), startRadius: 0, endRadius: side / 2))

        var stage = context
        stage.scaleBy(x: k, y: k)
        var deck = stage
        deck.translateBy(x: 0, y: 15)

        // Socle
        let baseRect = CGRect(x: 1, y: 1, width: 338, height: 308)
        let base = Path(roundedRect: baseRect, cornerRadius: 22, style: .continuous)
        var shadowed = deck
        shadowed.addFilter(.shadow(color: .black.opacity(0.45), radius: 10, x: 5.6, y: 5.6))
        let baseGradient = Gradient(stops: [
            .init(color: metalBase.mix(f.primary, 0.26).color, location: 0),
            .init(color: RGB(8.0 / 255, 10.0 / 255, 14.0 / 255).mix(f.primary, 0.11).color, location: 0.52),
            .init(color: metalBase.mix(f.secondary, 0.24).color, location: 1)
        ])
        shadowed.fill(base, with: .linearGradient(baseGradient, startPoint: CGPoint(x: 1, y: 1), endPoint: CGPoint(x: 339, y: 309)))
        deck.stroke(base, with: .color(edge), lineWidth: 1)
        deck.draw(text("VELOURS / ANALOGUE", 8, f.primary.mix(.white, 0.65).color), at: CGPoint(x: 25, y: 283), anchor: .topLeading)
        deck.draw(text("33⅓ RPM", 9, f.primary.mix(.white, 0.4).color), at: CGPoint(x: 252, y: 264), anchor: .topLeading)
        deck.draw(text(f.onRecord ? "LECTURE / 33⅓ RPM" : "EN PAUSE / BRAS LEVÉ", 6, pastel.color), at: CGPoint(x: 25, y: 15), anchor: .topLeading)

        // Plateau
        let platter = ellipse(12, 25, 262, 262)
        deck.fill(platter, with: .color(ink(0x030805)))
        deck.stroke(platter, with: .color(edge), lineWidth: 1)

        // Disque (tourne)
        var rotor = deck
        let center = DeckGeometry.recordCenter
        rotor.translateBy(x: center.x, y: center.y)
        rotor.rotate(by: .degrees(f.rotation))
        rotor.translateBy(x: -center.x, y: -center.y)
        let disc = ellipse(15, 28, 256, 256)
        rotor.fill(disc, with: .radialGradient(Gradient(colors: [RGB(26.0 / 255, 28.0 / 255, 31.0 / 255).mix(f.primary, 0.035).color, RGB(5.0 / 255, 6.0 / 255, 8.0 / 255).color]),
                                               center: center, startRadius: 0, endRadius: 128))
        rotor.stroke(disc, with: .color(ink(0x050906)), lineWidth: 3)
        for i in 0..<49 {
            let d = 122 + CGFloat(i) * 2.55
            let groove = ellipse(center.x - d / 2, center.y - d / 2, d, d)
            rotor.stroke(groove, with: .color(RGB(37.0 / 255, 39.0 / 255, 43.0 / 255).mix(f.primary, i % 3 == 0 ? 0.09 : 0.035).color), lineWidth: i % 3 == 0 ? 0.7 : 0.4)
        }
        let labelRect = CGRect(x: center.x - 53.5, y: center.y - 53.5, width: 107, height: 107)
        let label = Path(ellipseIn: labelRect)
        if let cover = cover {
            var clipped = rotor
            clipped.clip(to: label)
            let w = cover.size.width, h = cover.size.height
            let scale = max(labelRect.width / max(1, w), labelRect.height / max(1, h))
            let drawRect = CGRect(x: labelRect.midX - w * scale / 2, y: labelRect.midY - h * scale / 2, width: w * scale, height: h * scale)
            clipped.draw(Image(uiImage: cover), in: drawRect)
        } else {
            rotor.fill(label, with: .linearGradient(Gradient(colors: [f.primary.mix(.white, 0.15).color, metalBase.mix(f.secondary, 0.3).color]),
                                                    startPoint: CGPoint(x: labelRect.minX, y: labelRect.minY), endPoint: CGPoint(x: labelRect.maxX, y: labelRect.maxY)))
            rotor.draw(text("v.", 34, ink(0xDFEDE0), weight: .semibold), at: center, anchor: .center)
        }
        rotor.stroke(label, with: .color(edge), lineWidth: 1)
        let spindle = ellipse(center.x - 3.5, center.y - 3.5, 7, 7)
        rotor.fill(spindle, with: .color(ink(0xC4D4C7)))
        rotor.stroke(spindle, with: .color(ink(0x263B2D)), lineWidth: 1)

        // Reflets fixes : le disque tourne dessous.
        let sheen = Gradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: Color(.sRGB, red: 225.0 / 255, green: 246.0 / 255, blue: 229.0 / 255, opacity: 27.0 / 255), location: 0.24),
            .init(color: .clear, location: 0.37),
            .init(color: .clear, location: 0.65),
            .init(color: Color(.sRGB, red: 225.0 / 255, green: 246.0 / 255, blue: 229.0 / 255, opacity: 23.0 / 255), location: 0.76),
            .init(color: .clear, location: 1)
        ])
        deck.fill(disc, with: .linearGradient(sheen, startPoint: CGPoint(x: 15, y: 28), endPoint: CGPoint(x: 271, y: 284)))

        // Moteur
        let motor = ellipse(258, 22, 42, 42)
        deck.fill(motor, with: .color(ink(0x0B120F)))
        deck.stroke(motor, with: .color(edge), lineWidth: 1)
        deck.fill(ellipse(264, 28, 30, 30), with: .radialGradient(metal(f.primary), center: CGPoint(x: 279, y: 43), startRadius: 0, endRadius: 15))

        // Bras
        var arm = deck
        arm.translateBy(x: 0, y: CGFloat(f.lift))
        arm.translateBy(x: DeckGeometry.armPivot.x, y: DeckGeometry.armPivot.y)
        arm.rotate(by: .degrees(f.armAngle))
        arm.translateBy(x: -DeckGeometry.armPivot.x, y: -DeckGeometry.armPivot.y)
        let round = StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round)
        arm.stroke(line(CGPoint(x: 279, y: 43), CGPoint(x: 279, y: 25)), with: .color(ink(0xA6B9AD)), style: round)
        let weight = Path(roundedRect: CGRect(x: 269, y: 18, width: 20, height: 11), cornerRadius: 3)
        arm.fill(weight, with: .color(darkTint))
        arm.stroke(weight, with: .color(edge), lineWidth: 1)
        var shadowArm = arm
        shadowArm.translateBy(x: 4, y: 7)
        shadowArm.stroke(armPath, with: .color(.black.opacity(0.5)), style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
        arm.stroke(armPath, with: .color(darkTint), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
        arm.stroke(armPath, with: .color(ink(0xAFC2B5)), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
        arm.stroke(armPath, with: .color(ink(0xE0F1E6)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        let head = polygon([CGPoint(x: 210, y: 164), CGPoint(x: 224, y: 169), CGPoint(x: 216, y: 193), CGPoint(x: 202, y: 188)])
        arm.fill(head, with: .color(darkTint))
        arm.stroke(head, with: .color(ink(0xA6BCAE)), lineWidth: 1)
        arm.fill(polygon([CGPoint(x: 210, y: 171), CGPoint(x: 216, y: 173), CGPoint(x: 212, y: 186), CGPoint(x: 206, y: 184)]), with: .color(pastel.color))
        arm.stroke(line(CGPoint(x: 215, y: 191), CGPoint(x: 212, y: 196)), with: .color(ink(0xD7E4DA)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        arm.fill(ellipse(273, 37, 12, 12), with: .radialGradient(metal(f.primary), center: CGPoint(x: 279, y: 43), startRadius: 0, endRadius: 6))

        // Réglage de vitesse et bouton
        let pitch = Path(roundedRect: CGRect(x: 304, y: 162, width: 13, height: 34), cornerRadius: 5)
        deck.fill(pitch, with: .color(darkTint))
        deck.stroke(pitch, with: .color(edge), lineWidth: 1)
        let button = ellipse(276, 234, 20, 20)
        deck.fill(button, with: .color(ink(0x0B120E)))
        deck.stroke(button, with: .color(edge), lineWidth: 1)
        deck.fill(ellipse(283, 241, 6, 6), with: .color(pastel.color))

        // Notes de musique qui flottent pendant la lecture
        guard f.notes else { return }
        let symbols = ["♪", "♫", "♬", "♪", "♫", "♩"]
        let xs: [CGFloat] = [0.10, 0.18, 0.31, 0.75, 0.86, 0.66]
        let ys: [CGFloat] = [0.65, 0.34, 0.13, 0.20, 0.70, 0.83]
        let count = side < 100 ? 2 : (side < 220 ? 4 : symbols.count)
        for i in 0..<count {
            let lifetime = 3.0 + Double(i % 3) * 0.45
            let local = f.time - Double(i) * 0.48
            guard local >= 0 else { continue }
            let p = local.truncatingRemainder(dividingBy: lifetime) / lifetime
            let peak = i % 2 == 0 ? 0.85 : 0.67, hold = i % 2 == 0 ? 0.68 : 0.52
            var opacity: Double
            if p < 0.2 { opacity = peak * (p / 0.2) }
            else if p < 0.66 { opacity = peak + (hold - peak) * ((p - 0.2) / 0.46) }
            else { opacity = hold * (1 - (p - 0.66) / 0.34) }
            let dy = side * 0.015 + (-side * 0.20 - side * 0.015) * CGFloat(p)
            let dx = side * (i % 2 == 0 ? 0.045 : -0.04) * CGFloat(p)
            var note = context
            note.opacity = max(0, opacity)
            note.addFilter(.shadow(color: .black.opacity(0.65), radius: 3, x: 0, y: 2))
            let font = max(12, side * (i % 2 == 0 ? 0.078 : 0.061))
            note.draw(text(symbols[i], font, f.accent.color, weight: .semibold), at: CGPoint(x: side * xs[i] + dx, y: side * ys[i] + dy), anchor: .topLeading)
        }
    }
}

/// La platine animée : à utiliser en grand (En écoute) comme en petit (accueil).
struct VinylDeck: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    let coverPath: String?
    @StateObject private var motion = DeckMotion()
    @State private var image: UIImage? = nil
    @State private var palette: AmbientPalette? = nil

    var body: some View {
        let settings = store.settings
        let theme = store.theme
        let onRecord = player.isPlaying && !player.isClipActive
        let spin = onRecord && settings.animateVinyl
        let fallback = AmbientPalette(main: RGB(137.0 / 255, 175.0 / 255, 153.0 / 255), secondary: RGB(137.0 / 255, 175.0 / 255, 153.0 / 255).scaled(0.78), neutral: true)
        let colors = palette ?? fallback
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !(spin || motion.needsFrames(onRecord, at: Date())))) { timeline in
                let arm = motion.arm(at: timeline.date, onRecord: onRecord, progress: player.progressFraction())
                let frame = DeckFrame(rotation: player.vinylAngle(at: timeline.date), armAngle: arm.angle, lift: arm.lift,
                                      onRecord: onRecord, notes: spin, time: timeline.date.timeIntervalSinceReferenceDate,
                                      primary: colors.main, secondary: colors.secondary, accent: theme.accentRGB)
                let cover = image
                Canvas { context, _ in
                    VinylRenderer.draw(frame, cover: cover, in: &context, side: side)
                }
                .frame(width: side, height: side)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Platine Velours · 33⅓ tours · " + (onRecord ? "lecture" : "bras levé"))
        .task(id: coverPath) {
            guard let full = store.fileURL(coverPath)?.path else { image = nil; palette = nil; return }
            image = await CoverCache.shared.load(full, size: 160)
            palette = await CoverCache.shared.palette(full)
        }
    }
}
