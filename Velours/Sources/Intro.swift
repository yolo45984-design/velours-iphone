import SwiftUI

// MARK: - Animation d'ouverture (StartupIntro + IntroMotion de Velours PC)

enum IntroMotion {
    static let duration = 1.85, fadeStart = 1.45
    static func clamp(_ x: Double) -> Double { x.isNaN ? 0 : max(0, min(1, x)) }
    static func smooth(_ x: Double) -> Double { let p = clamp(x); return p * p * (3 - 2 * p) }
    static func ease(_ x: Double) -> Double { let p = 1 - clamp(x); return 1 - p * p * p }
    static func logoOpacity(_ t: Double) -> Double { smooth((t - 0.06) / 0.40) }
    static func logoScale(_ t: Double) -> Double { 0.95 + 0.05 * ease((t - 0.06) / 0.58) }
    static func wordOpacity(_ t: Double) -> Double { smooth((t - 0.30) / 0.42) }
    static func wordOffset(_ t: Double) -> Double { 4 * (1 - ease((t - 0.30) / 0.48)) }
    static func layerOpacity(_ t: Double) -> Double { 1 - smooth((t - fadeStart) / (duration - fadeStart)) }
    static func scale(_ w: Double, _ h: Double) -> Double { max(0.65, min(1.8, min(w / 1080, h / 720))) }
}

struct StartupIntro: View {
    @Binding var visible: Bool
    @State private var start = Date()

    var body: some View {
        GeometryReader { proxy in
            TimelineView(.animation) { timeline in
                let t = max(0, min(IntroMotion.duration, timeline.date.timeIntervalSince(start)))
                // Sur iPhone, le logo est un peu plus grand que sur un écran de PC.
                let scale = IntroMotion.scale(Double(proxy.size.width), Double(proxy.size.height)) * 1.35
                ZStack {
                    Color.black
                    VStack(spacing: 0) {
                        Image("BrandLogo")
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 132 * scale, height: 132 * scale)
                            .clipShape(RoundedRectangle(cornerRadius: 30 * scale, style: .continuous))
                            .scaleEffect(IntroMotion.logoScale(t))
                            .opacity(IntroMotion.logoOpacity(t))
                        Text("velours")
                            .font(.system(size: 30 * scale, weight: .semibold))
                            .foregroundStyle(Color(.sRGB, red: 241.0 / 255, green: 242.0 / 255, blue: 246.0 / 255, opacity: 1))
                            .opacity(IntroMotion.wordOpacity(t))
                            .offset(y: IntroMotion.wordOffset(t) * scale)
                            .padding(.top, 19 * scale)
                    }
                    .offset(y: -10 * scale)
                }
                .opacity(IntroMotion.layerOpacity(t))
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottomTrailing) {
            Button("Passer") { visible = false }
                .font(.system(size: 13))
                .foregroundStyle(Color(.sRGB, red: 115.0 / 255, green: 118.0 / 255, blue: 129.0 / 255, opacity: 1))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .padding(22)
        }
        .contentShape(Rectangle())
        .onTapGesture { visible = false }
        .task {
            start = Date()
            try? await Task.sleep(nanoseconds: UInt64(IntroMotion.duration * 1_000_000_000))
            visible = false
        }
        .accessibilityLabel("Velours")
    }
}
