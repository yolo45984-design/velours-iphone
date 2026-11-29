import SwiftUI
import UIKit

/// Velours reste en portrait ; seul le clip en plein écran peut pivoter.
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var allowLandscape = false

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return AppDelegate.allowLandscape ? .allButUpsideDown : .portrait
    }

    @MainActor static func setLandscape(_ allowed: Bool) {
        allowLandscape = allowed
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        for window in scene.windows {
            var controller = window.rootViewController
            while let current = controller {
                current.setNeedsUpdateOfSupportedInterfaceOrientations()
                controller = current.presentedViewController
            }
        }
        if !allowed {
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
    @StateObject private var actions = SongActions()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let library = LibraryStore()
        _store = StateObject(wrappedValue: library)
        _player = StateObject(wrappedValue: PlayerModel(store: library))
        _sync = StateObject(wrappedValue: PCSync(store: library))
        _importer = StateObject(wrappedValue: Importer(store: library))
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
                .environmentObject(actions)
                .preferredColorScheme(.dark)
                .tint(store.theme.accent)
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { store.saveNow() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var importer: Importer
    @State private var tab = 0

    var body: some View {
        let theme = store.theme
        TabView(selection: $tab) {
            NavigationStack { HomeView(tab: $tab) }
                .tabItem { Label("Accueil", systemImage: "house.fill") }
                .tag(0)
            NavigationStack { LibraryView() }
                .tabItem { Label("Bibliothèque", systemImage: "music.note.list") }
                .tag(1)
            NavigationStack { AlbumsView() }
                .tabItem { Label("Albums", systemImage: "square.stack.fill") }
                .tag(2)
            NavigationStack { PlaylistsView() }
                .tabItem { Label("Playlists", systemImage: "music.note.house.fill") }
                .tag(3)
            NavigationStack { ClipsView() }
                .tabItem { Label("Clips", systemImage: "play.rectangle.fill") }
                .tag(4)
        }
        .tint(theme.accent)
        .background(theme.background.ignoresSafeArea())
        .modifier(SongActionHost())
        .sheet(isPresented: $player.showNowPlaying) {
            NowPlayingView()
                .presentationDragIndicator(.visible)
        }
        .overlay(alignment: .top) { Toast() }
        .task { await importer.importInbox(silent: true) }
    }
}

/// Mini-lecteur au-dessus des onglets (à ajouter en bas de chaque page).
struct MiniPlayerInset: ViewModifier {
    @EnvironmentObject var player: PlayerModel

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if player.displayed != nil {
                MiniPlayer().padding(.horizontal, 10).padding(.bottom, 6)
            }
        }
    }
}

extension View {
    func miniPlayer() -> some View { modifier(MiniPlayerInset()) }

    /// Fond Velours pour une page.
    func veloursPage(_ theme: VeloursTheme) -> some View {
        self.scrollContentBackground(.hidden)
            .background(theme.background.ignoresSafeArea())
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
                                .font(.system(size: 11, weight: .bold))
                                .padding(3)
                                .background(theme.accent, in: RoundedRectangle(cornerRadius: 4))
                                .foregroundStyle(theme.ink)
                                .offset(x: 4, y: 4)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                        Text((player.isClipActive ? "Clip vidéo · " : "") + song.artist).font(.system(size: 12)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button { player.toggle() } label: {
                        Image(systemName: player.anyPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .foregroundStyle(theme.text)
                    }
                    .buttonStyle(.plain)
                    Button { player.next() } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 18))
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

    var body: some View {
        let text = player.message ?? importer.message ?? store.lastError
        Group {
            if let text = text {
                Text(text)
                    .font(.system(size: 14, weight: .medium))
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
        store.lastError = nil
    }
}
