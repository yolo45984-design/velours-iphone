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
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
            Text(subtitle).font(.system(size: 12)).foregroundStyle(theme.muted).lineLimit(1)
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
                    Text(song.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(song.artist).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
                Spacer()
                Image(systemName: "play.fill")
                    .font(.system(size: 15, weight: .bold))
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
            Text(label.uppercased()).font(.system(size: 11, weight: .bold)).tracking(1.4).foregroundStyle(theme.accent)
            Text(title).font(.display(28)).foregroundStyle(theme.text).multilineTextAlignment(.center)
            Text(subtitle).font(.system(size: 14)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .coverGlow(cover, into: $glow)
    }
}

// MARK: - Accueil

struct HomeView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var importer: Importer
    @Binding var tab: Int
    @State private var showImporter = false
    @State private var glow: Color = .clear

    var body: some View {
        let theme = store.theme
        let clips = store.clipSongs
        let albums = Array(store.albums.prefix(16))
        let artists = Array(store.artists.sorted { $0.songCount > $1.songCount }.prefix(16))
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("velours").font(.brand(40)).foregroundStyle(theme.accent)
                    Text("VOTRE MUSIQUE. VOTRE ESPACE.").font(.system(size: 10, weight: .semibold)).tracking(2).foregroundStyle(theme.muted)
                }
                .padding(.top, 4)

                if store.songs.isEmpty {
                    welcome(theme)
                } else {
                    if let song = player.displayed { nowCard(song, theme) }

                    if !clips.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(title: "Clips vidéo", subtitle: "\(clips.count) clip(s) sur votre iPhone")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 14) {
                                    ForEach(clips.prefix(12)) { song in
                                        Button { player.openClip(song) } label: { ClipCard(song: song, height: 170).frame(width: 290) }
                                            .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "Vos albums")
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 14) {
                                ForEach(albums) { album in
                                    NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                                        AlbumCard(title: album.title, subtitle: album.artist, cover: album.cover, width: 150)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if !store.data.mixes.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(title: "Vos playlists")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 14) {
                                    ForEach(store.data.mixes) { mix in
                                        NavigationLink { PlaylistDetailView(mixID: mix.id) } label: {
                                            AlbumCard(title: mix.name, subtitle: "\(mix.songIDs.count) titre(s)", cover: store.mixCover(mix), width: 150)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle(title: "Artistes")
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 16) {
                                ForEach(artists) { artist in
                                    NavigationLink { ArtistView(name: artist.name) } label: {
                                        VStack(spacing: 8) {
                                            CoverView(path: artist.cover, size: 96, radius: 48)
                                            Text(artist.name).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.text).lineLimit(1)
                                        }
                                        .frame(width: 104)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(title: "Ajoutés récemment")
                        SongList(songs: Array(store.recentSongs.prefix(8)))
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .background(
            ZStack {
                theme.background
                RadialGradient(colors: [glow.opacity(0.35), .clear], center: .topLeading, startRadius: 10, endRadius: 460)
            }
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 1.2), value: glow)
        )
        .coverGlow(player.displayed?.cover, into: $glow)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { SettingsView() } label: { Image(systemName: "gearshape.fill").foregroundStyle(theme.text) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayer()
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await importer.importFiles(urls) } }
        }
    }

    private func welcome(_ theme: VeloursTheme) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Votre musique, sur votre iPhone.").font(.display(28)).foregroundStyle(theme.text)
            Text("Récupérez toute votre bibliothèque Velours PC — musiques, pochettes, playlists et clips vidéo — par le Wi-Fi. Ou importez des fichiers depuis l'app Fichiers.")
                .font(.system(size: 15)).foregroundStyle(theme.muted)
            NavigationLink { SyncView() } label: {
                Label("Récupérer ma bibliothèque PC", systemImage: "wifi").frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
            Button { showImporter = true } label: {
                Label("Importer depuis Fichiers", systemImage: "folder").frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
        }
        .padding(22)
        .background(theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func nowCard(_ song: Song, _ theme: VeloursTheme) -> some View {
        Button { player.showNowPlaying = true } label: {
            HStack(spacing: 14) {
                CoverView(path: song.cover, size: 74, radius: 12)
                VStack(alignment: .leading, spacing: 4) {
                    Text(player.isClipActive ? "CLIP VIDÉO" : (player.isPlaying ? "EN ÉCOUTE" : "EN PAUSE"))
                        .font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundStyle(theme.accent)
                    Text(song.title).font(.display(19)).foregroundStyle(theme.text).lineLimit(1)
                    Text(song.artist).font(.system(size: 13)).foregroundStyle(theme.muted).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.up").foregroundStyle(theme.muted)
            }
            .padding(14)
            .background(theme.panel.opacity(0.9), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Bibliothèque

struct LibraryView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var importer: Importer
    @State private var mode = 0
    @State private var query = ""
    @State private var showImporter = false

    var body: some View {
        let theme = store.theme
        List {
            Picker("Affichage", selection: $mode) {
                Text("Titres").tag(0)
                Text("Artistes").tag(1)
                Text("Favoris").tag(2)
                Text("Récents").tag(3)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if mode == 1 {
                let artists = store.artists.filter { query.isEmpty || $0.name.velourKey.contains(query.velourKey) }
                ForEach(artists) { artist in
                    NavigationLink { ArtistView(name: artist.name) } label: {
                        HStack(spacing: 12) {
                            CoverView(path: artist.cover, size: 50, radius: 25)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(artist.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.text)
                                Text("\(artist.songCount) titre(s)").font(.system(size: 13)).foregroundStyle(theme.muted)
                            }
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            } else {
                let base: [Song] = mode == 2 ? store.favoriteSongs : (mode == 3 ? store.recentSongs : store.sorted(store.songs))
                let songs = store.search(query, in: base)
                if songs.isEmpty {
                    EmptyState(icon: mode == 2 ? "heart" : "music.note",
                               title: mode == 2 ? "Aucun favori" : (store.songs.isEmpty ? "Bibliothèque vide" : "Aucun résultat"),
                               text: mode == 2 ? "Glissez un titre vers la droite pour l'ajouter à vos favoris." : "Récupérez votre bibliothèque PC dans Réglages, ou importez des fichiers.")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    PlayButtons(songs: songs)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    SongList(songs: songs)
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $query, prompt: "Titre, artiste, album")
        .navigationTitle("Bibliothèque")
        .toolbar {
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
        .veloursPage(theme)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await importer.importFiles(urls) } }
        }
    }
}

struct ArtistView: View {
    @EnvironmentObject var store: LibraryStore
    let name: String

    var body: some View {
        let theme = store.theme
        let songs = store.artistSongs(name)
        let albumCount = Set(songs.map { $0.album.velourKey }).count
        List {
            HeroHeader(label: "Artiste", title: name, subtitle: "\(songs.count) titre(s) · \(albumCount) album(s)", cover: songs.first(where: { $0.cover != nil })?.cover, round: true)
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
    @State private var query = ""

    var body: some View {
        let theme = store.theme
        let albums = store.albums.filter { query.isEmpty || ($0.title + " " + $0.artist).velourKey.contains(query.velourKey) }
        ScrollView {
            if albums.isEmpty {
                EmptyState(icon: "square.stack", title: "Aucun album", text: "Vos albums apparaissent ici dès que votre musique est sur l'iPhone.")
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 20) {
                    ForEach(albums) { album in
                        NavigationLink { AlbumDetailView(albumID: album.id) } label: {
                            AlbumCard(title: album.title, subtitle: album.artist, cover: album.cover)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
            }
        }
        .searchable(text: $query, prompt: "Album ou artiste")
        .navigationTitle("Albums")
        .veloursPage(theme)
    }
}

struct AlbumDetailView: View {
    @EnvironmentObject var store: LibraryStore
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
        .veloursPage(theme)
    }
}

// MARK: - Playlists

struct PlaylistsView: View {
    @EnvironmentObject var store: LibraryStore
    @State private var askName = false
    @State private var newName = ""

    var body: some View {
        let theme = store.theme
        List {
            Button { askName = true } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(theme.ink)
                        .frame(width: 58, height: 58)
                        .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Text("Nouvelle playlist").font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.accent)
                }
            }
            .listRowBackground(Color.clear)
            ForEach(store.data.mixes) { mix in
                NavigationLink { PlaylistDetailView(mixID: mix.id) } label: {
                    HStack(spacing: 12) {
                        CoverView(path: store.mixCover(mix), size: 58, radius: 12)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(mix.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(theme.text)
                            Text("\(mix.songIDs.count) titre(s)" + (mix.fromPC ? " · depuis le PC" : "")).font(.system(size: 13)).foregroundStyle(theme.muted)
                        }
                    }
                }
                .listRowBackground(Color.clear)
            }
            .onDelete { offsets in
                let ids = offsets.map { store.data.mixes[$0].id }
                for id in ids { store.deleteMix(id) }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Playlists")
        .veloursPage(theme)
        .alert("Nouvelle playlist", isPresented: $askName) {
            TextField("Nom", text: $newName)
            Button("Créer") { store.createMix(newName); newName = "" }
            Button("Annuler", role: .cancel) { newName = "" }
        }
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
                            .font(.system(size: 22))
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
