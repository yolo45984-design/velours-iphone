import SwiftUI
import UIKit

/// Velours pivote avec l'iPhone (mode paysage avec menu latéral).
/// Réglages › « Faire pivoter l’écran » peut la garder en portrait ; le clip en plein écran pivote toujours.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var rotationEnabled = true
    static var clipFullscreen = false

    static var orientations: UIInterfaceOrientationMask {
        return (rotationEnabled || clipFullscreen) ? .allButUpsideDown : .portrait
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return AppDelegate.orientations
    }

    /// Clip en plein écran : toujours libre de pivoter.
    @MainActor static func setLandscape(_ allowed: Bool) {
        clipFullscreen = allowed
        refreshOrientation()
    }

    /// Réglage « Faire pivoter l’écran ».
    @MainActor static func setRotation(_ enabled: Bool) {
        guard rotationEnabled != enabled else { return }
        rotationEnabled = enabled
        refreshOrientation()
    }

    @MainActor private static func refreshOrientation() {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        for window in scene.windows {
            var controller = window.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
        }
        if orientations == .portrait {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
        }
    }
}

@main
struct VeloursApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store: LibraryStore
    @StateObject private var player: PlayerModel
    @StateObject private var sync: PCSync
    @StateObject private var importer: Importer
    @StateObject private var remote: RemoteDownloads
    @StateObject private var eclipse = EclipseEngine()
    @StateObject private var actions = SongActions()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let library = LibraryStore()
        _store = StateObject(wrappedValue: library)
        _player = StateObject(wrappedValue: PlayerModel(store: library))
        _sync = StateObject(wrappedValue: PCSync(store: library))
        _importer = StateObject(wrappedValue: Importer(store: library))
        _remote = StateObject(wrappedValue: RemoteDownloads(store: library))
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(player)
                .environmentObject(sync)
                .environmentObject(importer)
                .environmentObject(remote)
                .environmentObject(eclipse)
                .environmentObject(actions)
                .preferredColorScheme(.dark)
                .tint(store.theme.accent)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { store.saveNow() }
            if phase == .active { remote.wake() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var importer: Importer
    @EnvironmentObject var remote: RemoteDownloads
    @EnvironmentObject var actions: SongActions
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var tab = 0
    @State private var intro: Bool? = nil

    var body: some View {
        let theme = store.theme
        // iPhone à l'horizontale : menu latéral à gauche, la barre du bas disparaît.
        // Le TabView reste le même dans les deux sens : chaque onglet garde sa page ouverte en pivotant.
        let landscape = verticalSizeClass == .compact
        HStack(spacing: 0) {
            if landscape {
                SideMenu(tab: $tab)
            }
            TabView(selection: $tab) {
                NavigationStack { HomeView(tab: $tab) }
                    .landscapeTabBar()
                    .tabItem { Label(VeloursTab.home.title, systemImage: VeloursTab.home.icon) }
                    .tag(VeloursTab.home.rawValue)
                NavigationStack { LibraryView() }
                    .landscapeTabBar()
                    .tabItem { Label(VeloursTab.library.title, systemImage: VeloursTab.library.icon) }
                    .tag(VeloursTab.library.rawValue)
                NavigationStack { DownloadsView() }
                    .landscapeTabBar()
                    .tabItem { Label(VeloursTab.downloads.title, systemImage: VeloursTab.downloads.icon) }
                    .badge(remote.activeCount)
                    .tag(VeloursTab.downloads.rawValue)
                NavigationStack { AlbumsView() }
                    .landscapeTabBar()
                    .tabItem { Label(VeloursTab.albums.title, systemImage: VeloursTab.albums.icon) }
                    .tag(VeloursTab.albums.rawValue)
                NavigationStack { PlaylistsView() }
                    .landscapeTabBar()
                    .tabItem { Label(VeloursTab.playlists.title, systemImage: VeloursTab.playlists.icon) }
                    .tag(VeloursTab.playlists.rawValue)
            }
            .tint(theme.accent)
        }
        .background(theme.background.ignoresSafeArea())
        .modifier(SongActionHost(active: !player.showNowPlaying))
        .sheet(isPresented: $player.showNowPlaying) {
            NowPlayingView()
                .presentationDragIndicator(.visible)
        }
        .sheet(item: Binding(get: { player.showNowPlaying ? nil : actions.openArtist }, set: { actions.openArtist = $0 })) { request in
            NavigationStack {
                ArtistView(name: request.name)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { actions.openArtist = nil } } }
            }
        }
        .overlay(alignment: .top) { Toast() }
        .overlay {
            if intro == true {
                StartupIntro(visible: Binding(get: { intro == true }, set: { if !$0 { withAnimation(.easeOut(duration: 0.2)) { intro = false } } }))
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .onAppear {
            if intro == nil { intro = store.settings.startupAnimation && !UIAccessibility.isReduceMotionEnabled }
            AppDelegate.setRotation(store.settings.rotation)
        }
        .onChange(of: store.settings.rotation) { _, enabled in AppDelegate.setRotation(enabled) }
        .task { await importer.importInbox(silent: true) }
        .task { remote.wake() }
        .task(id: player.displayed?.cover) { await refreshAmbience() }
        .onChange(of: store.settings.coverAmbience) { _, _ in Task { await refreshAmbience() } }
    }

    /// « La couleur de votre musique » : la lumière prend les couleurs de la pochette, doucement.
    private func refreshAmbience() async {
        let palette = await CoverCache.shared.palette(store.fileURL(player.displayed?.cover)?.path)
        let seconds = max(0.5, min(6, store.settings.lightTransition))
        withAnimation(.easeInOut(duration: seconds)) { store.ambient = palette }
    }
}

/// Mini-lecteur au-dessus des onglets (à ajouter en bas de chaque page).
/// En paysage, la page laisse aussi la barre du bas au menu latéral.
struct MiniPlayerInset: ViewModifier {
    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) { BottomMiniPlayer() }
            .landscapeTabBar()
    }
}

extension View {
    func miniPlayer() -> some View { modifier(MiniPlayerInset()) }

    /// Fond Velours pour une page : couleur de fond, lumière de la pochette, éclipse.
    func veloursPage(_ theme: VeloursTheme) -> some View {
        self.scrollContentBackground(.hidden)
            .background(VeloursBackdrop())
            .miniPlayer()
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel

    var body: some View {
        let theme = store.theme
        if let song = player.displayed {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        CoverView(path: song.cover, size: 46, radius: 9)
                        if player.isClipActive {
                            Image(systemName: "play.rectangle.fill")
                                .font(.ui(size: 11, weight: .bold))
                                .padding(3)
                                .background(theme.accent, in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(theme.ink)
                                .offset(x: 4, y: 4)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title).font(.ui(size: 15, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                        Text((player.isClipActive ? "Clip vidéo · " : "") + song.artist).font(.ui(size: 12)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button { player.toggle() } label: {
                        Image(systemName: player.anyPlaying ? "pause.fill" : "play.fill")
                            .font(.ui(size: 22, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .foregroundStyle(theme.text)
                    }
                    .buttonStyle(.plain)
                    Button { player.next() } label: {
                        Image(systemName: "forward.fill")
                            .font(.ui(size: 18))
                            .frame(width: 40, height: 44)
                            .foregroundStyle(theme.text)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    GeometryReader { proxy in
                        let total = max(1, player.duration)
                        let fraction = min(1, max(0, player.position() / total))
                        ZStack(alignment: .leading) {
                            Rectangle().fill(theme.text.opacity(0.08))
                            Rectangle().fill(theme.accent).frame(width: proxy.size.width * fraction)
                        }
                    }
                    .frame(height: 2.5)
                }
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(theme.text.opacity(0.08), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 16, y: 6)
            .contentShape(Rectangle())
            .onTapGesture { player.showNowPlaying = true }
        }
    }
}

struct Toast: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var importer: Importer
    @EnvironmentObject var remote: RemoteDownloads

    var body: some View {
        let text = player.message ?? importer.message ?? remote.message ?? store.lastError
        Group {
            if let text = text {
                Text(text)
                    .font(.ui(size: 14, weight: .medium))
                    .foregroundStyle(store.theme.text)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(store.theme.accent.opacity(0.35), lineWidth: 1))
                    .padding(.top, 6)
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { clear() }
                    .task(id: text) {
                        try? await Task.sleep(nanoseconds: 3_200_000_000)
                        clear()
                    }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: text)
    }

    private func clear() {
        player.message = nil
        importer.message = nil
        remote.message = nil
        store.lastError = nil
    }
}
