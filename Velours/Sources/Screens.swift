import SwiftUI
import UniformTypeIdentifiers

// MARK: - Cartes réutilisées

/// Pochette qui remplit tout son cadre (cartes de clips, en-têtes).
struct CoverBackdrop: View {
    @EnvironmentObject var store: LibraryStore
    let path: String?
    @State private var image: UIImage? = nil

    var body: some View {
        Rectangle()
            .fill(store.theme.card)
            .overlay {
                if let image = image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
            .task(id: path) {
                guard let full = store.fileURL(path)?.path else { image = nil; return }
                image = await CoverCache.shared.load(full, size: 420)
            }
    }
}

struct AlbumCard: View {
    @EnvironmentObject var store: LibraryStore
    let title: String
    let subtitle: String
    let cover: String?
    var width: CGFloat? = nil

    var body: some View {
        let theme = store.theme
        VStack(alignment: .leading, spacing: 6) {
            CoverView(path: cover, size: width, radius: 14)
                .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
            Text(title).font(.ui(size: 15, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
            Text(subtitle).font(.ui(size: 12)).foregroundStyle(theme.muted).lineLimit(1)
        }
        .frame(width: width)
    }
}

struct ClipCard: View {
    @EnvironmentObject var store: LibraryStore
    let song: Song
    var height: CGFloat = 190

    var body: some View {
        let theme = store.theme
        ZStack(alignment: .bottomLeading) {
            CoverBackdrop(path: song.cover)
                .blur(radius: 14)
                .overlay(Color.black.opacity(0.25))
            HStack {
                Spacer()
                CoverView(path: song.cover, size: height * 0.62, radius: 12)
                    .shadow(color: .black.opacity(0.5), radius: 14, y: 8)
                Spacer()
            }
            .frame(maxHeight: .infinity)
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.ui(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(song.artist).font(.ui(size: 12)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
                Spacer()
                Image(systemName: "play.fill")
                    .font(.ui(size: 15, weight: .bold))
                    .foregroundStyle(theme.ink)
                    .frame(width: 38, height: 38)
                    .background(theme.accent, in: Circle())
            }
            .padding(12)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
    }
}

struct PlayButtons: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    let songs: [Song]

    var body: some View {
        let theme = store.theme
        HStack(spacing: 10) {
            Button { player.play(songs, shuffled: false) } label: {
                Label("Lecture", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
            Button { player.play(songs, shuffled: true) } label: {
                Label("Aléatoire", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
        }
        .disabled(songs.isEmpty)
    }
}

/// En-tête avec grande pochette et halo (albums, artistes, playlists).
struct HeroHeader: View {
    @EnvironmentObject var store: LibraryStore
    let label: String
    let title: String
    let subtitle: String
    let cover: String?
    var round = false
    @State private var glow: Color = .clear

    var body: some View {
        let theme = store.theme
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [glow.opacity(0.5), glow.opacity(0)], center: .center, startRadius: 30, endRadius: 170))
                    .frame(width: 330, height: 330)
                CoverView(path: cover, size: 230, radius: round ? 115 : 22)
                    .shadow(color: .black.opacity(0.45), radius: 20, y: 12)
            }
            .frame(height: 270)
            Text(label.uppercased()).font(.ui(size: 11, weight: .bold)).tracking(1.4).foregroundStyle(theme.accent)
            Text(title).font(.display(28)).foregroundStyle(theme.text).multilineTextAlignment(.center)
            Text(subtitle).font(.ui(size: 14)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .coverGlow(cover, into: $glow)
    }
}

// MARK: - Bibliothèque

struct LibraryView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var importer: Importer
    @EnvironmentObject var player: PlayerModel
    @State private var mode = 0
    @State private var query = ""
    @State private var showImporter = false
    @State private var selecting = false
    @State private var selection = Set<UUID>()

    var body: some View {
        let theme = store.theme
        let base: [Song] = mode == 2 ? store.favoriteSongs : (mode == 3 ? store.recentSongs : (mode == 4 ? store.clipSongs : store.sorted(store.songs)))
        let songs = store.search(query, in: base)
        List {
            Picker("Affichage", selection: $mode) {
                Text("Titres").tag(0)
                Text("Artistes").tag(1)
                Text("Favoris").tag(2)
                Text("Récents").tag(3)
                Text("Clips").tag(4)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if mode == 1 {
                let artists = store.artists.filter { query.isEmpty || $0.name.velourKey.contains(query.velourKey) }
                ForEach(artists) { artist in
                    NavigationLink { ArtistView(name: artist.name) } label: {
                        HStack(spacing: 12) {
                            ArtistPortrait(name: artist.name, size: 50)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(artist.name).font(.ui(size: 16, weight: .semibold)).foregroundStyle(theme.text)
                                Text("\(artist.songCount) titre(s)").font(.ui(size: 13)).foregroundStyle(theme.muted)
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            } else if mode == 4 && songs.isEmpty {
                EmptyState(icon: "play.rectangle", title: "Aucun clip pour l'instant",
                           text: "Cochez « Avec le clip vidéo » en téléchargeant, ou touchez un titre longuement › Télécharger le clip vidéo. Les clips de Velours PC arrivent avec Récupérer ma bibliothèque PC.")
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else if mode == 4 {
                ForEach(songs) { song in
                    Button { player.openClip(song) } label: { ClipCard(song: song, height: 200) }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                if songs.isEmpty {
                    EmptyState(icon: mode == 2 ? "heart" : "music.note",
                               title: mode == 2 ? "Aucun favori" : (store.songs.isEmpty ? "Bibliothèque vide" : "Aucun résultat"),
                               text: mode == 2 ? "Glissez un titre vers la droite pour l'ajouter à vos favoris." : "Récupérez votre bibliothèque PC dans Réglages, téléchargez une musique, ou importez des fichiers.")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    if !selecting {
                        PlayButtons(songs: songs)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    SongList(songs: songs, selection: selecting ? $selection : nil)
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Titre, artiste, album")
        .navigationTitle("Bibliothèque")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if mode != 1 && mode != 4 && !songs.isEmpty {
                    Button(selecting ? "OK" : "Sélectionner") { selecting.toggle(); selection.removeAll() }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Trier par", selection: Binding(get: { store.settings.sort }, set: { value in store.updateSettings { $0.sort = value } })) {
                        Text("Titre").tag("title")
                        Text("Artiste").tag("artist")
                        Text("Album").tag("album")
                        Text("Ajout récent").tag("recent")
                    }
                    Divider()
                    Button { showImporter = true } label: { Label("Importer depuis Fichiers", systemImage: "folder") }
                    Button { Task { await importer.importInbox() } } label: { Label("Importer le dossier « À importer »", systemImage: "tray.and.arrow.down") }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(VeloursBackdrop())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selecting {
                SelectionBar(selection: $selection, ordered: songs) { selecting = false }
            } else {
                BottomMiniPlayer()
            }
        }
        .onChange(of: mode) { _, _ in selecting = false; selection.removeAll() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await importer.importFiles(urls) } }
        }
    }
}

struct ArtistView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var actions: SongActions
    let name: String

    var body: some View {
        let theme = store.theme
        let songs = store.artistSongs(name)
        let albumCount = Set(songs.map { $0.album.velourKey }).count
        List {
            VStack(spacing: 14) {
                ArtistPortrait(name: name, size: 200)
                    .shadow(color: .black.opacity(0.45), radius: 20, y: 12)
                Text("ARTISTE").font(.ui(size: 11, weight: .bold)).tracking(1.4).foregroundStyle(theme.accent)
                Text(name).font(.display(28)).foregroundStyle(theme.text).multilineTextAlignment(.center)
                Text("\(songs.count) titre(s) · \(albumCount) album(s)").font(.ui(size: 14)).foregroundStyle(theme.muted)
                Button { actions.artistPhoto = ArtistRequest(name: name) } label: {
                    Label("Changer la photo", systemImage: "camera")
                }
                .font(.ui(size: 13, weight: .semibold))
                .foregroundStyle(theme.accent)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            PlayButtons(songs: songs)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            SongList(songs: songs)
        }
        .listStyle(.plain)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .veloursPage(theme)
    }
}

// MARK: - Albums

struct AlbumsView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var actions: SongActions
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var query = ""

    var body: some View {
        let theme = store.theme
        let albums = store.albums.filter { query.isEmpty || ($0.title + " " + $0.artist).velourKey.contains(query.velourKey) }
        let portraitColumns = store.settings.coverSize > 200 ? 1 : (store.settings.coverSize < 150 ? 3 : 2)
        // À l'horizontale : plus de pochettes par ligne (2, 4 ou 5 selon la taille choisie).
        let columns = verticalSizeClass == .compact ? (portraitColumns == 3 ? 5 : portraitColumns * 2) : portraitColumns
        ScrollView {
            if albums.isEmpty {
                EmptyState(icon: "square.stack", title: "Aucun album", text: "Vos albums apparaissent ici dès que votre musique est sur l'iPhone.")
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: columns), spacing: 20) {
                    ForEach(albums) { album in
                        NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                            AlbumCard(title: album.title, subtitle: album.artist, cover: album.cover)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button { actions.editAlbum = album } label: { Label("Personnaliser l’album", systemImage: "paintbrush") }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
            }
        }
        .searchable(text: $query, prompt: "Album ou artiste")
        .navigationTitle("Albums")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { actions.createAlbum = SongSelectionRequest(songIDs: []) } label: { Label("Créer un album", systemImage: "plus") }
                    if !store.data.hiddenAlbums.isEmpty {
                        Button { store.restoreAlbums() } label: { Label("Restaurer des albums (\(store.data.hiddenAlbums.count))", systemImage: "arrow.uturn.backward") }
                    }
                } label: { Image(systemName: "plus.circle") }
            }
        }
        .veloursPage(theme)
    }
}

struct AlbumDetailView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var actions: SongActions
    let albumID: String

    var body: some View {
        let theme = store.theme
        let album = store.albums.first(where: { $0.id == albumID })
        let songs = album.map { store.items($0.songIDs) } ?? []
        let total = songs.reduce(0) { $0 + $1.duration }
        List {
            HeroHeader(label: "Album", title: album?.title ?? "Album", subtitle: (album?.artist ?? "") + " · \(songs.count) titre(s) · \(Int(total / 60)) min", cover: album?.cover)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            PlayButtons(songs: songs)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            SongList(songs: songs, numbered: true, showCover: false)
        }
        .listStyle(.plain)
        .navigationTitle(album?.title ?? "Album")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let album = album {
                        Button { actions.editAlbum = album } label: { Label("Personnaliser l’album", systemImage: "paintbrush") }
                        Button { actions.playlistSongs = SongSelectionRequest(songIDs: album.songIDs) } label: { Label("Ajouter à une playlist…", systemImage: "music.note.list") }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .veloursPage(theme)
    }
}

// MARK: - Playlists

struct PlaylistsView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var actions: SongActions

    var body: some View {
        let theme = store.theme
        List {
            Button { actions.editMix = MixEditRequest(mixID: nil) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(.ui(size: 20, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .frame(width: 58, height: 58)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Text("Nouvelle playlist").font(.ui(size: 16, weight: .semibold)).foregroundStyle(theme.accent)
                }
            }
            .listRowBackground(Color.clear)
            ForEach(store.data.mixes) { mix in
                NavigationLink { PlaylistDetailView(mixID: mix.id) } label: {
                    HStack(spacing: 12) {
                        CoverView(path: store.mixCover(mix), size: 58, radius: 12)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mix.name).font(.ui(size: 16, weight: .semibold)).foregroundStyle(theme.text)
                            Text("\(mix.songIDs.count) titre(s)" + (mix.fromPC ? " · depuis le PC" : "")).font(.ui(size: 13)).foregroundStyle(theme.muted)
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .contextMenu {
                    Button { actions.editMix = MixEditRequest(mixID: mix.id) } label: { Label("Personnaliser la playlist", systemImage: "paintbrush") }
                }
            }
            .onDelete { offsets in
                let ids = offsets.map { store.data.mixes[$0].id }
                for id in ids { store.deleteMix(id) }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Playlists")
        .veloursPage(theme)
    }
}

struct PlaylistDetailView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var actions: SongActions
    @Environment(\.dismiss) private var dismiss
    let mixID: String
    @State private var showPicker = false
    @State private var askRename = false
    @State private var newName = ""
    @State private var askDelete = false

    var body: some View {
        let theme = store.theme
        let mix = store.mix(mixID)
        let songs = mix.map { store.items($0.songIDs) } ?? []
        List {
            HeroHeader(label: "Playlist", title: mix?.name ?? "Playlist", subtitle: (mix?.details.isEmpty == false ? mix!.details + " · " : "") + "\(songs.count) titre(s)", cover: mix.flatMap { store.mixCover($0) })
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            PlayButtons(songs: songs)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            Button { showPicker = true } label: {
                Label("Ajouter des titres", systemImage: "plus.circle").foregroundStyle(theme.accent)
            }
            .listRowBackground(Color.clear)
            ForEach(songs) { song in
                Button { player.play(songs, start: song) } label: { SongRow(song: song) }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .contextMenu {
                        SongMenu(song: song,
                                 onAddToPlaylist: { actions.addToPlaylist(song) },
                                 onAttachClip: { actions.attachClip(song) },
                                 onDelete: { actions.delete(song) })
                    }
            }
            .onDelete { offsets in store.removeFromMix(mixID, at: offsets) }
            .onMove { source, destination in store.moveInMix(mixID, from: source, to: destination) }
        }
        .listStyle(.plain)
        .navigationTitle(mix?.name ?? "Playlist")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { actions.editMix = MixEditRequest(mixID: mixID) } label: { Label("Personnaliser la playlist", systemImage: "paintbrush") }
                    Button { newName = mix?.name ?? ""; askRename = true } label: { Label("Renommer", systemImage: "pencil") }
                    Button(role: .destructive) { askDelete = true } label: { Label("Supprimer la playlist", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .veloursPage(theme)
        .sheet(isPresented: $showPicker) { SongPicker(mixID: mixID) }
        .alert("Renommer la playlist", isPresented: $askRename) {
            TextField("Nom", text: $newName)
            Button("Renommer") { store.renameMix(mixID, to: newName) }
            Button("Annuler", role: .cancel) { }
        }
        .confirmationDialog("Supprimer cette playlist ?", isPresented: $askDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { store.deleteMix(mixID); dismiss() }
        } message: {
            Text("Les morceaux restent dans votre bibliothèque.")
        }
    }
}

struct SongPicker: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let mixID: String
    @State private var query = ""
    @State private var selection = Set<UUID>()

    var body: some View {
        let theme = store.theme
        let songs = store.search(query, in: store.sorted(store.songs))
        NavigationStack {
            List(songs) { song in
                Button {
                    if selection.contains(song.id) { selection.remove(song.id) } else { selection.insert(song.id) }
                } label: {
                    HStack {
                        SongRow(song: song)
                        Image(systemName: selection.contains(song.id) ? "checkmark.circle.fill" : "circle")
                            .font(.ui(size: 22))
                            .foregroundStyle(selection.contains(song.id) ? theme.accent : theme.muted)
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.background)
            .searchable(text: $query, prompt: "Rechercher")
            .navigationTitle("Ajouter des titres")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter (\(selection.count))") {
                        let ordered = songs.map { $0.id }.filter { selection.contains($0) }
                        store.add(ordered, toMix: mixID)
                        dismiss()
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
    }
}

// MARK: - Clips

struct ClipsView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel

    var body: some View {
        let theme = store.theme
        let clips = store.clipSongs
        ScrollView {
            if clips.isEmpty {
                VStack(spacing: 18) {
                    EmptyState(icon: "play.rectangle", title: "Aucun clip pour l'instant",
                               text: "Sur Velours PC, cochez « clip vidéo » en téléchargeant, ou faites clic droit › Télécharger le clip vidéo. Puis Réglages › Récupérer ma bibliothèque PC.")
                    NavigationLink { SyncView() } label: { Label("Récupérer ma bibliothèque PC", systemImage: "wifi") }
                        .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
                }
                .padding(.top, 40)
            } else {
                LazyVStack(spacing: 18) {
                    ForEach(clips) { song in
                        Button { player.openClip(song) } label: { ClipCard(song: song, height: 210) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
            }
        }
        .navigationTitle("Clips vidéo")
        .veloursPage(theme)
    }
}
