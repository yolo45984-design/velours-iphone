import SwiftUI

// MARK: - Les cinq pages de Velours (barre du bas en portrait, menu latéral en paysage)

enum VeloursTab: Int, CaseIterable, Identifiable {
    case home = 0, library, downloads, albums, playlists

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "Accueil"
        case .library: return "Bibliothèque"
        case .downloads: return "Télécharger"
        case .albums: return "Albums"
        case .playlists: return "Playlists"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .library: return "music.note.list"
        case .downloads: return "arrow.down.circle.fill"
        case .albums: return "square.stack.fill"
        case .playlists: return "music.note.house.fill"
        }
    }
}

// MARK: - Paysage : la barre du bas laisse la place au menu latéral

struct LandscapeTabBar: ViewModifier {
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func body(content: Content) -> some View {
        content.toolbar(verticalSizeClass == .compact ? .hidden : .automatic, for: .tabBar)
    }
}

extension View {
    /// Masque la barre d'onglets du bas quand l'iPhone est à l'horizontale.
    func landscapeTabBar() -> some View { modifier(LandscapeTabBar()) }
}

/// Mini-lecteur du bas de page, en portrait. En paysage, le disque du menu latéral le remplace
/// (la hauteur de l'écran est précieuse).
struct BottomMiniPlayer: View {
    @EnvironmentObject var player: PlayerModel
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        if player.displayed != nil && verticalSizeClass != .compact {
            MiniPlayer().padding(.horizontal, 10).padding(.bottom, 6)
        }
    }
}

// MARK: - Menu latéral

/// Menu du mode paysage : logo Velours, pages avec pastille lumineuse qui glisse,
/// badge des téléchargements, et le disque en cours qui tourne en bas.
struct SideMenu: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var remote: RemoteDownloads
    @Binding var tab: Int
    @Namespace private var pill

    static let width: CGFloat = 92

    var body: some View {
        let theme = store.theme
        GeometryReader { proxy in
            let height = proxy.size.height
            let brand: CGFloat = height >= 320 ? 44 : 0
            let disc: CGFloat = player.displayed != nil ? 64 : 0
            let slot = min(60, max(36, (height - brand - disc - 12) / CGFloat(VeloursTab.allCases.count)))
            let labels = slot >= 46
            VStack(spacing: 0) {
                if brand > 0 {
                    Image("BrandLogo")
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .shadow(color: theme.accent.opacity(0.35), radius: 8)
                        .frame(height: brand)
                        .accessibilityHidden(true)
                }
                ForEach(VeloursTab.allCases) { item in
                    entry(item, theme: theme, height: slot, labels: labels)
                }
                Spacer(minLength: 0)
                if player.displayed != nil {
                    NowPlayingDisc()
                        .frame(height: disc)
                }
            }
            .padding(.vertical, 6)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .frame(width: SideMenu.width)
        .background { backdrop(theme) }
        .sensoryFeedback(.selection, trigger: tab)
    }

    private func entry(_ item: VeloursTab, theme: VeloursTheme, height: CGFloat, labels: Bool) -> some View {
        let selected = tab == item.rawValue
        let badge = item == .downloads ? remote.activeCount : 0
        return Button {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) { tab = item.rawValue }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    if selected {
                        Capsule(style: .continuous)
                            .fill(LinearGradient(colors: [theme.accent, theme.accent.opacity(0.72)], startPoint: .top, endPoint: .bottom))
                            .shadow(color: theme.accent.opacity(0.5), radius: 10, y: 2)
                            .matchedGeometryEffect(id: "pastille", in: pill)
                    }
                    Image(systemName: item.icon)
                        .font(.ui(size: 17, weight: .semibold))
                        .foregroundStyle(selected ? theme.ink : theme.muted)
                        .symbolEffect(.bounce, value: selected)
                }
                .frame(width: 52, height: 32)
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text("\(badge)")
                            .font(.ui(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Color(hex: 0xFF6B6B), in: Capsule())
                            .overlay(Capsule().stroke(theme.panel, lineWidth: 2))
                            .offset(x: 7, y: -6)
                    }
                }
                if labels {
                    Text(item.title)
                        .font(.ui(size: 10, weight: selected ? .bold : .medium))
                        .foregroundStyle(selected ? theme.text : theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(badge > 0 ? item.title + ", \(badge) en cours" : item.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Verre dépoli teinté, lueur de la pochette en bas, fin filet lumineux sur le bord.
    private func backdrop(_ theme: VeloursTheme) -> some View {
        ZStack(alignment: .trailing) {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(colors: [theme.panel.opacity(0.94), theme.background.opacity(0.9)], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [theme.lightMain.alpha(0.24), theme.lightMain.alpha(0)], center: .bottomLeading, startRadius: 0, endRadius: 260)
            LinearGradient(colors: [theme.text.opacity(0), theme.text.opacity(0.12), theme.text.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(width: 1)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Disque en cours (bas du menu latéral)

/// La pochette tourne comme un 33 tours, l'anneau avance avec le morceau.
/// Toucher : « En écoute ». Petit bouton : lecture/pause. Appui long : précédent, suivant.
struct NowPlayingDisc: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let theme = store.theme
        if let song = player.displayed {
            let spinning = player.anyPlaying && store.settings.animateVinyl && !reduceMotion
            ZStack(alignment: .bottomTrailing) {
                Button { player.showNowPlaying = true } label: {
                    ZStack {
                        Circle().stroke(theme.text.opacity(0.12), lineWidth: 3)
                        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                            let total = max(1, player.duration)
                            let fraction = min(1, max(0, player.position() / total))
                            Circle()
                                .trim(from: 0, to: fraction)
                                .stroke(theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !spinning)) { timeline in
                            let turn = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) / 6 * 360
                            CoverView(path: song.cover, size: 40, radius: 20)
                                .overlay {
                                    Circle()
                                        .fill(theme.background)
                                        .frame(width: 7, height: 7)
                                        .overlay(Circle().stroke(theme.text.opacity(0.25), lineWidth: 1))
                                }
                                .rotationEffect(.degrees(spinning ? turn : 0))
                        }
                    }
                    .frame(width: 52, height: 52)
                    .shadow(color: theme.accent.opacity(player.anyPlaying ? 0.35 : 0), radius: 10)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("En écoute : " + song.title + ", " + song.artist)
                .contextMenu {
                    Button { player.toggle() } label: {
                        Label(player.anyPlaying ? "Pause" : "Lecture", systemImage: player.anyPlaying ? "pause.fill" : "play.fill")
                    }
                    Button { player.next() } label: { Label("Suivant", systemImage: "forward.fill") }
                    Button { player.previous() } label: { Label("Précédent", systemImage: "backward.fill") }
                }
                Button { player.toggle() } label: {
                    Image(systemName: player.anyPlaying ? "pause.fill" : "play.fill")
                        .font(.ui(size: 9, weight: .bold))
                        .foregroundStyle(theme.ink)
                        .frame(width: 22, height: 22)
                        .background(theme.accent, in: Circle())
                        .overlay(Circle().stroke(theme.panel, lineWidth: 2))
                        .padding(4)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .offset(x: 8, y: 6)
                .accessibilityLabel(player.anyPlaying ? "Pause" : "Lecture")
            }
            .frame(maxWidth: .infinity)
        }
    }
}
