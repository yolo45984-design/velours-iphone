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
                        .font(.ui(size: max(12, (size ?? 140) * 0.3)))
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
            if let found = await CoverCache.shared.palette(full) { color = found.main.color } else { color = fallback }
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
        let compact = store.settings.compact
        HStack(spacing: compact ? 10 : 12) {
            if let number = number {
                Text("\(number)")
                    .font(.ui(size: 13, weight: .medium).monospacedDigit())
                    .foregroundStyle(theme.muted)
                    .frame(width: 24)
            }
            if showCover { CoverView(path: song.cover, size: compact ? 38 : 50, radius: compact ? 6 : 8) }
            VStack(alignment: .leading, spacing: compact ? 1 : 3) {
                Text(song.title)
                    .font(.ui(size: compact ? 15 : 16, weight: .semibold))
                    .foregroundStyle(isCurrent ? theme.accent : theme.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if store.hasClip(song) {
                        Text("CLIP")
                            .font(.ui(size: 9, weight: .heavy))
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(theme.accent.opacity(0.18), in: Capsule())
                            .foregroundStyle(theme.accent)
                    }
                    Text(song.artist + (song.album.isEmpty ? "" : " · " + song.album))
                        .font(.ui(size: 13))
                        .foregroundStyle(theme.muted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if song.favorite {
                Image(systemName: "heart.fill").font(.ui(size: 12)).foregroundStyle(theme.accent)
            }
            Text(formatTime(song.duration))
                .font(.ui(size: 12).monospacedDigit())
                .foregroundStyle(theme.muted)
        }
        .padding(.vertical, compact ? 1 : 4)
        .contentShape(Rectangle())
    }
}

/// Menu contextuel commun à tous les titres.
struct SongMenu: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var actions: SongActions
    @EnvironmentObject var remote: RemoteDownloads
    let song: Song
    var onAddToPlaylist: () -> Void
    var onAttachClip: () -> Void
    var onDelete: () -> Void
    var inMix: String? = nil

    var body: some View {
        Button { player.playNext(song) } label: { Label("Lire ensuite", systemImage: "text.insert") }
        Button { player.addToQueue(song) } label: { Label("Ajouter à la file", systemImage: "text.append") }
        Button { actions.editSong = song } label: { Label("Modifier le titre et sa pochette", systemImage: "pencil") }
        Button(action: onAddToPlaylist) { Label("Ajouter à une playlist…", systemImage: "music.note.list") }
        Button { actions.albumSongs = SongSelectionRequest(songIDs: [song.id]) } label: { Label("Ajouter à un album…", systemImage: "square.stack") }
        Button { store.toggleFavorite(song.id) } label: {
            Label(song.favorite ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: song.favorite ? "heart.slash" : "heart")
        }
        Button { actions.openArtist = ArtistRequest(name: song.artist) } label: { Label("Voir l’artiste", systemImage: "person.crop.circle") }
        Divider()
        if store.hasClip(song) {
            Button { player.openClip(song) } label: { Label("Regarder le clip vidéo", systemImage: "play.rectangle") }
        } else {
            Button { remote.requestClip(for: song) } label: { Label("Télécharger le clip vidéo (par le PC)", systemImage: "arrow.down.circle") }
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
    @Published var editSong: Song? = nil
    @Published var albumSongs: SongSelectionRequest? = nil
    @Published var createAlbum: SongSelectionRequest? = nil
    @Published var playlistSongs: SongSelectionRequest? = nil
    @Published var deleteMany: SongSelectionRequest? = nil
    @Published var editMix: MixEditRequest? = nil
    @Published var editAlbum: AlbumGroup? = nil
    @Published var artistPhoto: ArtistRequest? = nil
    @Published var openArtist: ArtistRequest? = nil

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
    var selection: Binding<Set<UUID>>? = nil

    var body: some View {
        ForEach(Array(songs.enumerated()), id: \.element.id) { offset, song in
            Button {
                if let selection = selection {
                    if selection.wrappedValue.contains(song.id) { selection.wrappedValue.remove(song.id) } else { selection.wrappedValue.insert(song.id) }
                } else {
                    player.play(songs, start: song)
                }
            } label: {
                HStack(spacing: 10) {
                    if let selection = selection {
                        Image(systemName: selection.wrappedValue.contains(song.id) ? "checkmark.circle.fill" : "circle")
                            .font(.ui(size: 22))
                            .foregroundStyle(selection.wrappedValue.contains(song.id) ? store.theme.accent : store.theme.muted)
                    }
                    SongRow(song: song, showCover: showCover, number: numbered ? (song.trackNumber > 0 ? song.trackNumber : offset + 1) : nil)
                }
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

/// Fenêtres liées aux actions sur un titre. Attachées à la racine, et dans « En écoute »
/// (une fenêtre ne peut s'ouvrir que depuis l'écran affiché au premier plan).
struct SongActionHost: ViewModifier {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var importer: Importer
    @EnvironmentObject var actions: SongActions
    var active: Bool = true

    private func bind<T>(_ keyPath: ReferenceWritableKeyPath<SongActions, T?>) -> Binding<T?> {
        Binding(get: { active ? actions[keyPath: keyPath] : nil }, set: { actions[keyPath: keyPath] = $0 })
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: bind(\.playlistTarget)) { song in PlaylistPicker(songIDs: [song.id]) }
            .sheet(item: bind(\.editSong)) { song in EditSongSheet(songID: song.id) }
            .sheet(item: bind(\.albumSongs)) { request in AlbumChooserSheet(request: request) }
            .sheet(item: bind(\.createAlbum)) { request in CreateAlbumSheet(request: request) }
            .sheet(item: bind(\.playlistSongs)) { request in PlaylistPicker(songIDs: request.songIDs) }
            .sheet(item: bind(\.editMix)) { request in EditMixSheet(request: request) }
            .sheet(item: bind(\.editAlbum)) { album in EditAlbumSheet(album: album) }
            .sheet(item: bind(\.artistPhoto)) { request in ArtistPhotoSheet(request: request) }
            .fileImporter(isPresented: Binding(get: { active && actions.showClipImporter }, set: { actions.showClipImporter = $0 }),
                          allowedContentTypes: [.movie, .mpeg4Movie, .quickTimeMovie], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first, let target = actions.clipTarget {
                    importer.importClip(url, for: target.id)
                }
                actions.clipTarget = nil
            }
            .confirmationDialog("Retirer ces titres de l'iPhone ?",
                                isPresented: Binding(get: { active && actions.deleteMany != nil }, set: { if !$0 { actions.deleteMany = nil } }),
                                titleVisibility: .visible) {
                Button("Retirer \(actions.deleteMany?.songIDs.count ?? 0) titre(s)", role: .destructive) {
                    if let request = actions.deleteMany {
                        player.forget(Set(request.songIDs))
                        store.deleteSongs(Set(request.songIDs))
                    }
                    actions.deleteMany = nil
                }
                Button("Annuler", role: .cancel) { actions.deleteMany = nil }
            } message: {
                Text("Les fichiers sont effacés de l'iPhone. Ils restent sur votre PC et reviennent à la prochaine récupération.")
            }
            .confirmationDialog("Supprimer ce titre de l'iPhone ?",
                                isPresented: Binding(get: { active && actions.deleteTarget != nil }, set: { if !$0 { actions.deleteTarget = nil } }),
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
                Text(subtitle).font(.ui(size: 13)).foregroundStyle(store.theme.muted)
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
            .font(.ui(size: 15, weight: .semibold))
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
            Image(systemName: icon).font(.ui(size: 42)).foregroundStyle(store.theme.accent)
            Text(title).font(.display(22)).foregroundStyle(store.theme.text).multilineTextAlignment(.center)
            Text(text).font(.ui(size: 14)).foregroundStyle(store.theme.muted).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}
