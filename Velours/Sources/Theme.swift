import SwiftUI
import UIKit

// MARK: - Couleurs Velours (mêmes teintes que Velours PC)

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

struct VeloursTheme {
    var accentKey: String
    var backgroundKey: String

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

    var accentHex: UInt32 { VeloursTheme.accents.first(where: { $0.key == accentKey })?.hex ?? 0xC8F58B }
    var accent: Color { Color(hex: accentHex) }
    var accentUI: UIColor { UIColor(accent) }
    var background: Color { Color(hex: VeloursTheme.backgrounds.first(where: { $0.key == backgroundKey })?.hex ?? 0x111315) }
    var panel: Color {
        switch backgroundKey {
        case "midnight": return Color(hex: 0x161D2D)
        case "plum": return Color(hex: 0x241D2B)
        default: return Color(hex: 0x181B1E)
        }
    }
    var card: Color {
        switch backgroundKey {
        case "midnight": return Color(hex: 0x20293C)
        case "plum": return Color(hex: 0x32273A)
        default: return Color(hex: 0x23272B)
        }
    }
    var text: Color { Color(hex: 0xF3F3F5) }
    var muted: Color { Color(hex: 0xA3A8B0) }
    var ink: Color { Color(hex: 0x162011) }
}

extension Font {
    /// Titres « éditoriaux » de Velours.
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
    static func brand(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .serif).italic() }
}

// MARK: - Pochettes (cache mémoire, décodage hors du fil principal)

final class CoverCache {
    static let shared = CoverCache()
    private let cache = NSCache<NSString, UIImage>()
    private let colors = NSCache<NSString, UIColor>()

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

    /// Couleur dominante d'une pochette (pour le halo et l'ambiance).
    func color(_ path: String?) async -> UIColor? {
        guard let path = path else { return nil }
        if let color = colors.object(forKey: path as NSString) { return color }
        let color: UIColor? = await Task.detached(priority: .utility) {
            guard let image = UIImage(contentsOfFile: path) else { return nil }
            return CoverPalette.dominant(image)
        }.value
        if let color = color { colors.setObject(color, forKey: path as NSString) }
        return color
    }
}

enum CoverPalette {
    /// Teinte vive la plus présente ; repli sur la moyenne pour les pochettes grises.
    static func dominant(_ image: UIImage) -> UIColor? {
        guard let cg = image.cgImage else { return nil }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        var buckets = [Double](repeating: 0, count: 12)
        var sums = [(Double, Double, Double)](repeating: (0, 0, 0), count: 12)
        var avg = (0.0, 0.0, 0.0)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
            avg.0 += r; avg.1 += g; avg.2 += b
            let color = UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            guard s > 0.25, v > 0.2 else { continue }
            let bucket = min(11, Int(h * 12))
            let weight = Double(s * v)
            buckets[bucket] += weight
            sums[bucket].0 += r * weight; sums[bucket].1 += g * weight; sums[bucket].2 += b * weight
        }
        let count = Double(side * side)
        if let best = buckets.indices.max(by: { buckets[$0] < buckets[$1] }), buckets[best] > count * 0.04 {
            let w = buckets[best]
            return brighten(UIColor(red: CGFloat(sums[best].0 / w), green: CGFloat(sums[best].1 / w), blue: CGFloat(sums[best].2 / w), alpha: 1))
        }
        return brighten(UIColor(red: CGFloat(avg.0 / count), green: CGFloat(avg.1 / count), blue: CGFloat(avg.2 / count), alpha: 1))
    }

    static func brighten(_ color: UIColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
        return UIColor(hue: h, saturation: min(1, s * 1.1), brightness: max(0.62, v), alpha: 1)
    }
}
