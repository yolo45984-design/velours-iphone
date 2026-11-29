import SwiftUI
import UIKit

// MARK: - Couleurs Velours (mêmes teintes que Velours PC)

/// Couleur RVB (0…1) facile à mélanger, comme les Color de WPF.
struct RGB: Equatable, Hashable {
    var r: Double
    var g: Double
    var b: Double

    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    init(hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }
    init(_ color: UIColor) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        r = Double(red); g = Double(green); b = Double(blue)
    }

    static let white = RGB(1, 1, 1)
    static let black = RGB(0, 0, 0)

    func mix(_ other: RGB, _ amount: Double) -> RGB {
        let t = max(0, min(1, amount))
        return RGB(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t)
    }
    func scaled(_ factor: Double) -> RGB { RGB(r * factor, g * factor, b * factor) }
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
    func alpha(_ opacity: Double) -> Color { Color(.sRGB, red: r, green: g, blue: b, opacity: max(0, min(1, opacity))) }
    var uiColor: UIColor { UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1) }

    /// Luminance relative (WCAG).
    var luminance: Double {
        func channel(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    /// Accent lisible tiré de la pochette (AccessibleAccent de Velours PC).
    var accessibleAccent: RGB {
        var c = mix(.white, 0.15)
        for _ in 0..<12 {
            if (c.luminance + 0.05) / (0.012 + 0.05) >= 5.2 { break }
            c = c.mix(.white, 0.09)
        }
        return c
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Couleurs de la pochette en cours (lumière d'ambiance, éclipse, platine).
struct AmbientPalette: Equatable {
    var main: RGB
    var secondary: RGB
    var neutral: Bool
}

struct VeloursTheme {
    var accentKey: String
    var backgroundKey: String
    var ambient: AmbientPalette? = nil
    var intensity: Double = 0.65

    static let accents: [(key: String, name: String, hex: UInt32)] = [
        ("lime", "Citron vert", 0xC8F58B),
        ("lavender", "Lavande", 0xBDA7FF),
        ("coral", "Corail", 0xFFAA93),
        ("ocean", "Océan", 0x73DBE8),
        ("rose", "Rose", 0xF4A8CE)
    ]
    static let backgrounds: [(key: String, name: String, hex: UInt32)] = [
        ("charcoal", "Anthracite", 0x111315),
        ("midnight", "Minuit", 0x101522),
        ("plum", "Prune", 0x1B151F)
    ]

    var manualAccentRGB: RGB { RGB(hex: VeloursTheme.accents.first(where: { $0.key == accentKey })?.hex ?? 0xC8F58B) }
    var accentHex: UInt32 { VeloursTheme.accents.first(where: { $0.key == accentKey })?.hex ?? 0xC8F58B }
    var accentRGB: RGB { ambient.map { $0.main.accessibleAccent } ?? manualAccentRGB }
    var accent: Color { accentRGB.color }
    var accentUI: UIColor { accentRGB.uiColor }
    var backgroundRGB: RGB { RGB(hex: VeloursTheme.backgrounds.first(where: { $0.key == backgroundKey })?.hex ?? 0x111315) }
    var background: Color { backgroundRGB.color }
    var basePanel: RGB {
        switch backgroundKey {
        case "midnight": return RGB(hex: 0x161D2D)
        case "plum": return RGB(hex: 0x241D2B)
        default: return RGB(hex: 0x181B1E)
        }
    }
    var baseCard: RGB {
        switch backgroundKey {
        case "midnight": return RGB(hex: 0x20293C)
        case "plum": return RGB(hex: 0x32273A)
        default: return RGB(hex: 0x23272B)
        }
    }
    var panelRGB: RGB { ambient.map { basePanel.mix($0.main, 0.085 * intensity) } ?? basePanel }
    var cardRGB: RGB { ambient.map { baseCard.mix($0.main, 0.12 * intensity) } ?? baseCard }
    var panel: Color { panelRGB.color }
    var card: Color { cardRGB.color }
    var line: Color { (ambient.map { RGB(hex: 0x353A42).mix($0.main, 0.32 * intensity) } ?? RGB(hex: 0x353A42)).color }
    var text: Color { Color(hex: 0xF3F3F5) }
    var muted: Color { Color(hex: 0xA3A8B0) }
    var ink: Color { Color(hex: 0x162011) }
    /// Couleurs de la lumière : la pochette, ou l'accent manuel.
    var lightMain: RGB { ambient?.main ?? manualAccentRGB }
    var lightSecondary: RGB { ambient?.secondary ?? manualAccentRGB.scaled(0.78) }
}

// MARK: - Typographies (Studio · Éditorial · Douce, comme sur Velours PC)

enum Typography {
    /// Mis à jour par la bibliothèque à chaque changement de réglage.
    static var scheme = "studio"

    static let choices: [(key: String, name: String, detail: String, faces: String)] = [
        ("studio", "Studio", "Net, moderne et musical.", "DIN Alternate · SF Pro"),
        ("editorial", "Éditorial", "L’élégance d’une revue musicale.", "Georgia · Gill Sans"),
        ("soft", "Douce", "Des lignes souples et chaleureuses.", "SF Rounded")
    ]

    static func display(_ size: CGFloat, scheme: String) -> Font {
        switch scheme {
        case "editorial": return .custom("Georgia-Bold", size: size)
        case "soft": return .system(size: size, weight: .semibold, design: .rounded)
        default: return .custom("DINAlternate-Bold", size: size)
        }
    }

    static func body(_ size: CGFloat, weight: Font.Weight, scheme: String) -> Font {
        switch scheme {
        case "editorial":
            let name: String
            switch weight {
            case .bold, .heavy, .black: name = "GillSans-Bold"
            case .semibold, .medium: name = "GillSans-SemiBold"
            case .light, .thin, .ultraLight: name = "GillSans-Light"
            default: name = "GillSans"
            }
            return .custom(name, size: size + 1)
        case "soft": return .system(size: size, weight: weight, design: .rounded)
        default: return .system(size: size, weight: weight)
        }
    }
}

extension Font {
    /// Titres de Velours (police choisie dans Réglages › Typographie).
    static func display(_ size: CGFloat) -> Font { Typography.display(size, scheme: Typography.scheme) }
    static func brand(_ size: CGFloat) -> Font { Typography.display(size, scheme: Typography.scheme) }
    /// Textes et menus.
    static func ui(size: CGFloat, weight: Font.Weight = .regular) -> Font { Typography.body(size, weight: weight, scheme: Typography.scheme) }
}

// MARK: - Pochettes (cache mémoire, décodage hors du fil principal)

final class CoverCache: @unchecked Sendable {
    static let shared = CoverCache()
    private let cache = NSCache<NSString, UIImage>()
    private let palettes = NSCache<NSString, PaletteBox>()

    final class PaletteBox {
        let value: AmbientPalette
        init(_ value: AmbientPalette) { self.value = value }
    }

    func cached(_ path: String, size: CGFloat) -> UIImage? {
        return cache.object(forKey: "\(path)#\(Int(size))" as NSString)
    }

    func load(_ path: String, size: CGFloat) async -> UIImage? {
        let key = "\(path)#\(Int(size))" as NSString
        if let image = cache.object(forKey: key) { return image }
        let scale: CGFloat = 3   // écrans Super Retina des iPhone Pro
        let image: UIImage? = await Task.detached(priority: .userInitiated) {
            guard let full = UIImage(contentsOfFile: path) else { return nil }
            let target = CGSize(width: size * scale, height: size * scale)
            if full.size.width * full.scale <= target.width * 1.2 { return full }
            return full.preparingThumbnail(of: CGSize(width: target.width, height: target.width * full.size.height / max(1, full.size.width))) ?? full
        }.value
        if let image = image { cache.setObject(image, forKey: key) }
        return image
    }

    /// Palette de la pochette (couleur principale et secondaire), calculée une seule fois.
    func palette(_ path: String?) async -> AmbientPalette? {
        guard let path = path else { return nil }
        if let box = palettes.object(forKey: path as NSString) { return box.value }
        let found: AmbientPalette? = await Task.detached(priority: .utility) {
            guard let image = UIImage(contentsOfFile: path) else { return nil }
            return CoverPalette.extract(image)
        }.value
        if let found = found { palettes.setObject(PaletteBox(found), forKey: path as NSString) }
        return found
    }
}

/// Palette d'une pochette : même calcul que CoverPalette.Extract de Velours PC.
enum CoverPalette {
    static func extract(_ image: UIImage) -> AmbientPalette? {
        guard let cg = image.cgImage else { return nil }
        let scale = min(1.0, 64.0 / Double(max(cg.width, cg.height)))
        let width = max(1, Int(Double(cg.width) * scale)), height = max(1, Int(Double(cg.height) * scale))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        let bins = 36
        var weights = [Double](repeating: 0, count: bins), supports = weights, saturations = weights, xs = weights, ys = weights
        var visible = 0.0, chromatic = 0.0, graySum = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[i + 3]) / 255
            if alpha < 0.12 { continue }
            // Pixels prémultipliés : on retrouve la vraie couleur.
            let r = Double(pixels[i]) / 255 / alpha, g = Double(pixels[i + 1]) / 255 / alpha, b = Double(pixels[i + 2]) / 255 / alpha
            let maxV = max(r, max(g, b)), minV = min(r, min(g, b)), delta = maxV - minV
            visible += alpha
            graySum += alpha * (0.2126 * r + 0.7152 * g + 0.0722 * b)
            let saturation = maxV <= 0 ? 0 : delta / maxV
            if saturation < 0.18 || maxV < 0.13 || delta < 0.065 { continue }
            var hue: Double
            if maxV == r { hue = 60 * ((g - b) / delta) } else if maxV == g { hue = 60 * (2 + (b - r) / delta) } else { hue = 60 * (4 + (r - g) / delta) }
            if hue < 0 { hue += 360 }
            let bin = Int(floor((hue + 5) / 10)) % bins
            let weight = alpha * (0.4 + 0.6 * saturation) * (0.45 + 0.55 * sqrt(maxV))
            let radians = hue * .pi / 180
            weights[bin] += weight; supports[bin] += alpha; saturations[bin] += saturation * weight
            xs[bin] += cos(radians) * weight; ys[bin] += sin(radians) * weight; chromatic += alpha
        }
        if visible < 1 { return nil }
        let minSupport = min(visible, max(2.5, visible * 0.006))
        if chromatic < minSupport {
            let level = (116 + min(1, graySum / visible) * 58) / 255
            return AmbientPalette(main: RGB(level, level, level), secondary: RGB(level * 0.82, level * 0.82, level * 0.82), neutral: true)
        }
        func distance(_ a: Int, _ b: Int) -> Int { let d = abs(a - b); return min(d, 36 - d) }
        func best(excluding excluded: Int) -> Int {
            var found = -1, score = 0.0
            for i in 0..<bins {
                if excluded >= 0 && distance(i, excluded) < 6 { continue }
                var s = 0.0
                for j in -2...2 {
                    let k = (i + j + 36) % 36
                    if excluded >= 0 && distance(k, excluded) < 4 { continue }
                    s += weights[k] * (j == 0 ? 1 : (abs(j) == 1 ? 0.75 : 0.35))
                }
                if s > score { score = s; found = i }
            }
            return found
        }
        func cluster(_ bin: Int) -> (hue: Double, saturation: Double, weight: Double, support: Double) {
            var weight = 0.0, support = 0.0, saturation = 0.0, x = 0.0, y = 0.0
            for j in -2...2 {
                let i = (bin + j + 36) % 36
                let influence = j == 0 ? 1 : (abs(j) == 1 ? 0.75 : 0.35)
                weight += weights[i] * influence; support += supports[i]
                saturation += saturations[i] * influence; x += xs[i] * influence; y += ys[i] * influence
            }
            var hue = atan2(y, x) * 180 / .pi
            if hue < 0 { hue += 360 }
            return (hue, weight <= 0 ? 0 : saturation / weight, weight, support)
        }
        let primary = best(excluding: -1)
        guard primary >= 0 else { return nil }
        let main = cluster(primary)
        if main.support < minSupport { return nil }
        let mainColor = hsv(main.hue, clamp(main.saturation * 0.94, 0.5, 0.9), 0.94)
        let secondaryBin = best(excluding: primary)
        let other = secondaryBin < 0 ? main : cluster(secondaryBin)
        let hasSecond = secondaryBin >= 0 && other.support >= minSupport && other.weight >= main.weight * 0.24 && other.support >= chromatic * 0.12
        let secondColor = hasSecond ? hsv(other.hue, clamp(other.saturation * 0.88, 0.45, 0.86), 0.83) : hsv(main.hue, clamp(main.saturation * 0.78, 0.4, 0.78), 0.76)
        return AmbientPalette(main: mainColor, secondary: secondColor, neutral: false)
    }

    static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double { max(low, min(high, value)) }

    static func hsv(_ hue: Double, _ saturation: Double, _ value: Double) -> RGB {
        let h = hue.truncatingRemainder(dividingBy: 360) / 60, c = value * saturation
        let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = value - c
        var r = 0.0, g = 0.0, b = 0.0
        if h < 1 { r = c; g = x } else if h < 2 { r = x; g = c } else if h < 3 { g = c; b = x } else if h < 4 { g = x; b = c } else if h < 5 { r = x; b = c } else { r = c; b = x }
        return RGB(r + m, g + m, b + m)
    }
}
