import SwiftUI
import AVKit
import UniformTypeIdentifiers
import MediaPlayer
import UIKit

// MARK: - Pochette

struct CoverView: View {
    @EnvironmentObject var store: LibraryStore
    let path: String?
    var size: CGFloat? = nil
    var radius: CGFloat = 10
    @State private var image: UIImage? = nil

    var body: some View {
        let theme = store.theme
        Rectangle()
            .fill(theme.card)
            .aspectRatio(1, contentMode: .fit)
            .frame(width: size, height: size)
            .overlay {
                ZStack {
                    Image(systemName: "music.note")
                        .font(.system(size: max(12, (size ?? 140) * 0.3)))
                        .foregroundStyle(theme.accent.opacity(0.75))
                    if let image = image {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .task(id: path) { await load() }
    }

    private func load() async {
        guard let full = store.fileURL(path)?.path else { image = nil; return }
        if let cached = CoverCache.shared.cached(full, size: size ?? 420) { image = cached; return }
        image = await CoverCache.shared.load(full, size: size ?? 420)
    }
}

/// Couleur dominante d'une pochette, pour les halos.
struct CoverGlow: ViewModifier {
    @EnvironmentObject var store: LibraryStore
    let path: String?
    @Binding var color: Color

    func body(content: Content) -> some View {
        content.task(id: path) {
            let fallback = store.theme.accent
            guard store.settings.coverAmbience, let full = store.fileURL(path)?.path else { color = fallback; return }
            if let found = await CoverCache.shared.color(full) { color = Color(found) } else { color = fallback }
        }
    }
}

extension View {
    func coverGlow(_ path: String?, into color: Binding<Color>) -> some View {
        modifier(CoverGlow(path: path, color: color))
    }
}

// MARK: - Ligne de titre

struct SongRow: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    let song: Song
    var showCover = true
    var number: Int? = nil

    var body: some View {
        let theme = store.theme
        let isCurrent = player.displayed?.id == song.id
        HStack(spacing: 12) {
            if let number = number {
                Text("\(number)")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.muted)
                    .frame(width: 24)
            }
            if showCover { CoverView(path: song.cover, size: 50, radius: 8) }
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isCurrent ? theme.accent : theme.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if store.hasClip(song) {
                        Text("CLIP")
                            .font(.system(size: 9, weight: .heavy))
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(theme.accent.opacity(0.18), in: Capsule())
                            .foregroundStyle(theme.accent)
                    }
                    Text(song.artist + (song.album.isEmpty ? "" : " · " + song.album))
                        .font(.system(size: 13))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if song.favorite {
                Image(systemName: "heart.fill").font(.system(size: 12)).foregroundStyle(theme.accent)
            }
            Text(formatTime(song.duration))
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(theme.muted)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// Menu contextuel commun à tous les titres.
struct SongMenu: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    let song: Song
    var onAddToPlaylist: () -> Void
    var onAttachClip: () -> Void
    var onDelete: () -> Void

    var body: some View {
        Button { player.playNext(song) } label: { Label("Lire ensuite", systemImage: "text.insert") }
        Button { player.addToQueue(song) } label: { Label("Ajouter à la file", systemImage: "text.append") }
        Button(action: onAddToPlaylist) { Label("Ajouter à une playlist…", systemImage: "music.note.list") }
        Button { store.toggleFavorite(song.id) } label: {
            Label(song.favorite ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: song.favorite ? "heart.slash" : "heart")
        }
        if store.hasClip(song) {
            Button { player.openClip(song) } label: { Label("Regarder le clip vidéo", systemImage: "play.rectangle") }
        }
        Button(action: onAttachClip) { Label(store.hasClip(song) ? "Remplacer le clip…" : "Ajouter un clip depuis Fichiers…", systemImage: "film") }
        Divider()
        Button(role: .destructive, action: onDelete) { Label("Supprimer de l'iPhone", systemImage: "trash") }
    }
}

// MARK: - Actions sur un titre (fenêtres ouvertes une seule fois, depuis la racine de l'app)

@MainActor
final class SongActions: ObservableObject {
    @Published var playlistTarget: Song? = nil
    @Published var clipTarget: Song? = nil
    @Published var showClipImporter = false
    @Published var deleteTarget: Song? = nil

    func addToPlaylist(_ song: Song) { playlistTarget = song }
    func attachClip(_ song: Song) { clipTarget = song; showClipImporter = true }
    func delete(_ song: Song) { deleteTarget = song }
}

// MARK: - Liste de titres réutilisable (bibliothèque, album, artiste, favoris…)

struct SongList: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var actions: SongActions
    let songs: [Song]
    var numbered = false
    var showCover = true

    var body: some View {
        ForEach(Array(songs.enumerated()), id: \.element.id) { offset, song in
            Button { player.play(songs, start: song) } label: {
                SongRow(song: song, showCover: showCover, number: numbered ? (song.trackNumber > 0 ? song.trackNumber : offset + 1) : nil)
            }
            .buttonStyle(.plain)
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(store.theme.card)
            .contextMenu {
                SongMenu(song: song,
                         onAddToPlaylist: { actions.addToPlaylist(song) },
                         onAttachClip: { actions.attachClip(song) },
                         onDelete: { actions.delete(song) })
            }
            .swipeActions(edge: .leading) {
                Button { store.toggleFavorite(song.id) } label: { Label("Favori", systemImage: song.favorite ? "heart.slash" : "heart") }
                    .tint(store.theme.accent)
            }
            .swipeActions(edge: .trailing) {
                Button { player.addToQueue(song) } label: { Label("File", systemImage: "text.append") }.tint(.indigo)
                Button { actions.addToPlaylist(song) } label: { Label("Playlist", systemImage: "music.note.list") }.tint(.gray)
            }
        }
    }
}

/// Fenêtres liées aux actions sur un titre, attachées une seule fois.
struct SongActionHost: ViewModifier {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var importer: Importer
    @EnvironmentObject var actions: SongActions

    func body(content: Content) -> some View {
        content
            .sheet(item: $actions.playlistTarget) { song in
                PlaylistPicker(songIDs: [song.id])
            }
            .fileImporter(isPresented: $actions.showClipImporter, allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first, let target = actions.clipTarget {
                    importer.importClip(url, for: target.id)
                }
                actions.clipTarget = nil
            }
            .confirmationDialog("Supprimer ce titre de l'iPhone ?",
                                isPresented: Binding(get: { actions.deleteTarget != nil }, set: { if !$0 { actions.deleteTarget = nil } }),
                                titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    if let song = actions.deleteTarget {
                        player.forget([song.id])
                        store.deleteSongs([song.id])
                    }
                    actions.deleteTarget = nil
                }
                Button("Annuler", role: .cancel) { actions.deleteTarget = nil }
            } message: {
                Text("Le fichier est effacé de l'iPhone. Il reste sur votre PC et revient à la prochaine récupération.")
            }
    }
}

// MARK: - Choix d'une playlist

struct PlaylistPicker: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let songIDs: [UUID]
    @State private var newName = ""
    @State private var askName = false

    var body: some View {
        let theme = store.theme
        NavigationStack {
            List {
                Button { askName = true } label: {
                    Label("Nouvelle playlist", systemImage: "plus.circle.fill").foregroundStyle(theme.accent)
                }
                .listRowBackground(theme.panel)
                ForEach(store.data.mixes) { mix in
                    Button {
                        store.add(songIDs, toMix: mix.id)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            CoverView(path: store.mixCover(mix), size: 44, radius: 8)
                            VStack(alignment: .leading) {
                                Text(mix.name).foregroundStyle(theme.text)
                                Text("\(mix.songIDs.count) titre(s)").font(.caption).foregroundStyle(theme.muted)
                            }
                        }
                    }
                    .listRowBackground(theme.panel)
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.background)
            .navigationTitle("Ajouter à une playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .alert("Nouvelle playlist", isPresented: $askName) {
                TextField("Nom", text: $newName)
                Button("Créer") {
                    store.createMix(newName, songs: songIDs)
                    newName = ""
                    dismiss()
                }
                Button("Annuler", role: .cancel) { newName = "" }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Vinyle (platine animée, comme sur Velours PC)

struct VinylView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    let coverPath: String?
    var glow: Color

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [glow.opacity(player.isPlaying ? 0.55 : 0.28), glow.opacity(0)], center: .center, startRadius: side * 0.3, endRadius: side * 0.62))
                    .frame(width: side * 1.25, height: side * 1.25)
                    .animation(.easeInOut(duration: 1.2), value: player.isPlaying)
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !player.isPlaying || !store.settings.animateVinyl)) { context in
                    record(side: side)
                        .rotationEffect(.degrees(store.settings.animateVinyl ? player.vinylAngle(at: context.date) : 0))
                }
                Tonearm(side: side, playing: player.isPlaying)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func record(side: CGFloat) -> some View {
        let disc = side * 0.86
        return ZStack {
            Circle().fill(Color(hex: 0x0B0B0D))
            ForEach(0..<14, id: \.self) { ring in
                Circle()
                    .stroke(Color.white.opacity(ring % 3 == 0 ? 0.07 : 0.035), lineWidth: 1)
                    .frame(width: disc * (0.96 - CGFloat(ring) * 0.04), height: disc * (0.96 - CGFloat(ring) * 0.04))
            }
            Circle()
                .fill(AngularGradient(colors: [.white.opacity(0.0), .white.opacity(0.09), .white.opacity(0.0), .white.opacity(0.06), .white.opacity(0.0)], center: .center))
            CoverView(path: coverPath, size: disc * 0.4, radius: disc * 0.2)
                .clipShape(Circle())
            Circle().fill(Color(hex: 0x0B0B0D)).frame(width: disc * 0.035, height: disc * 0.035)
        }
        .frame(width: disc, height: disc)
        .shadow(color: .black.opacity(0.55), radius: 18, y: 10)
    }
}

struct Tonearm: View {
    let side: CGFloat
    let playing: Bool

    var body: some View {
        ZStack(alignment: .top) {
            Capsule()
                .fill(LinearGradient(colors: [Color(hex: 0xD9DCE1), Color(hex: 0x8D9299)], startPoint: .leading, endPoint: .trailing))
                .frame(width: side * 0.022, height: side * 0.46)
            RoundedRectangle(cornerRadius: 3)
                .fill(Color(hex: 0x2A2D31))
                .frame(width: side * 0.05, height: side * 0.08)
                .offset(y: side * 0.43)
            Circle()
                .fill(Color(hex: 0x3A3E44))
                .frame(width: side * 0.09, height: side * 0.09)
                .offset(y: -side * 0.03)
        }
        .rotationEffect(.degrees(playing ? 24 : 6), anchor: .top)
        .offset(x: side * 0.4, y: -side * 0.36)
        .animation(.spring(response: 0.9, dampingFraction: 0.8), value: playing)
        .allowsHitTesting(false)
    }
}

// MARK: - Vidéo

final class PlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// Image du clip, intégrée dans l'interface (coins arrondis, halo).
struct ClipLayerView: UIViewRepresentable {
    let player: AVPlayer?

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        if uiView.playerLayer.player !== player { uiView.playerLayer.player = player }
    }
}

/// Plein écran natif d'iOS (avec image dans l'image et AirPlay).
struct FullscreenVideoView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.showsPlaybackControls = true
        controller.videoGravity = .resizeAspect
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player { controller.player = player }
    }
}

struct RoutePickerView: UIViewRepresentable {
    var tint: UIColor
    var active: UIColor

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = tint
        view.activeTintColor = active
        view.prioritizesVideoDevices = false
        return view
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tint
        uiView.activeTintColor = active
    }
}

struct SystemVolumeView: UIViewRepresentable {
    var tint: UIColor

    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.tintColor = tint
        return view
    }

    func updateUIView(_ uiView: MPVolumeView, context: Context) { uiView.tintColor = tint }
}

// MARK: - Petits éléments de style

struct SectionTitle: View {
    @EnvironmentObject var store: LibraryStore
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.display(22)).foregroundStyle(store.theme.text)
            if let subtitle = subtitle {
                Text(subtitle).font(.system(size: 13)).foregroundStyle(store.theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AccentButtonStyle: ButtonStyle {
    var accent: Color
    var ink: Color
    var filled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .padding(.horizontal, 18).padding(.vertical, 12)
            .foregroundStyle(filled ? ink : accent)
            .background(filled ? accent : accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct EmptyState: View {
    @EnvironmentObject var store: LibraryStore
    let icon: String
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 42)).foregroundStyle(store.theme.accent)
            Text(title).font(.display(22)).foregroundStyle(store.theme.text).multilineTextAlignment(.center)
            Text(text).font(.system(size: 14)).foregroundStyle(store.theme.muted).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}
