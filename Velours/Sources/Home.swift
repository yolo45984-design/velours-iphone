import SwiftUI

// MARK: - Accueil (HomePage de Velours PC : artistes, playlists en relief, albums à redécouvrir)

struct HomeView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var importer: Importer
    @EnvironmentObject var actions: SongActions
    @Binding var tab: Int
    @State private var showImporter = false

    var body: some View {
        let theme = store.theme
        let albums = store.albums
        let clips = store.clipSongs
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header(theme, albums: albums.count)
                if store.songs.isEmpty {
                    welcome(theme)
                } else {
                    nowChip(theme)
                    ArtistsRail()
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            SectionTitle(title: "Vos playlists en relief")
                            Button("Toutes") { tab = 4 }.font(.ui(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
                            Button { actions.editMix = MixEditRequest(mixID: nil) } label: { Image(systemName: "plus") }
                                .font(.ui(size: 15, weight: .bold)).foregroundStyle(theme.accent).padding(.leading, 10)
                        }
                        if store.data.mixes.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Une playlist pour chaque envie.").font(.ui(size: 16, weight: .semibold)).foregroundStyle(theme.text)
                                Text("Choisissez ses titres et sa pochette pour la retrouver ici.").font(.ui(size: 12)).foregroundStyle(theme.muted)
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.panel.opacity(0.9), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        } else {
                            PlaylistCoverFlow()
                        }
                    }
                    AlbumCarousel(albums: albums, tab: $tab)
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
                    HStack {
                        Text("Touchez une pochette pour ouvrir l’album, ou ▶ pour l’écouter.").font(.ui(size: 11)).foregroundStyle(theme.muted)
                        Spacer()
                        Button { tab = 1 } label: { Label("Ma bibliothèque", systemImage: "music.note") }
                            .font(.ui(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 24)
        }
        .background(VeloursBackdrop())
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Text("velours").font(.brand(22)).foregroundStyle(theme.accent)
            }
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

    private func header(_ theme: VeloursTheme, albums: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(store.settings.displayName.uppercased() + "  /  VOTRE COLLECTION")
                .font(.ui(size: 10, weight: .bold)).tracking(1.4).foregroundStyle(theme.accent).lineLimit(1)
            Text("Votre musique, à votre rythme.").font(.display(32)).foregroundStyle(theme.text)
            Text("\(albums) albums  ·  \(store.songs.count) titres  ·  \(store.data.mixes.count) playlists")
                .font(.ui(size: 12)).foregroundStyle(theme.muted)
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func nowChip(_ theme: VeloursTheme) -> some View {
        if let song = player.displayed {
            Button { player.showNowPlaying = true } label: {
                HStack(spacing: 12) {
                    VinylDeck(coverPath: song.cover).frame(width: 74, height: 74)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.isClipActive ? "CLIP VIDÉO" : (player.isPlaying ? "EN LECTURE" : "EN PAUSE"))
                            .font(.ui(size: 9, weight: .bold)).tracking(1.4).foregroundStyle(theme.accent)
                        Text(song.title).font(.ui(size: 15, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                        Text(song.artist).font(.ui(size: 12)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right").foregroundStyle(theme.muted)
                }
                .padding(.vertical, 6).padding(.horizontal, 10)
                .background(theme.panel.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ouvrir le vinyle en grand")
        } else {
            Button { player.play(store.sorted(store.songs)) } label: {
                Label("Écouter ma musique", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
        }
    }

    private func welcome(_ theme: VeloursTheme) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Votre premier album vous attend").font(.display(26)).foregroundStyle(theme.text)
            Text("Récupérez toute votre bibliothèque Velours PC (musiques, pochettes, playlists et clips vidéo) par le Wi-Fi. Ou téléchargez une musique, ou importez des fichiers depuis l'app Fichiers.")
                .font(.ui(size: 15)).foregroundStyle(theme.muted)
            NavigationLink { SyncView() } label: {
                Label("Récupérer ma bibliothèque PC", systemImage: "wifi").frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
            Button { tab = 2 } label: {
                Label("Télécharger une musique", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
            Button { showImporter = true } label: {
                Label("Importer depuis Fichiers", systemImage: "folder").frame(maxWidth: .infinity)
            }
            .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
        }
        .padding(22)
        .background(theme.panel.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: - Vos artistes (bulles avec photo ou initiales)

struct ArtistsRail: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var actions: SongActions

    var body: some View {
        let theme = store.theme
        let artists = store.artists
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title: "Vos artistes")
                Text("\(artists.count) artistes").font(.ui(size: 11)).foregroundStyle(theme.muted)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(artists) { artist in
                        VStack(spacing: 5) {
                            ZStack(alignment: .bottomTrailing) {
                                NavigationLink { ArtistView(name: artist.name) } label: { ArtistPortrait(name: artist.name, size: 84) }
                                    .buttonStyle(.plain)
                                Button { actions.artistPhoto = ArtistRequest(name: artist.name) } label: {
                                    Image(systemName: store.artistImage(artist.name) == nil ? "plus" : "pencil")
                                        .font(.ui(size: 11, weight: .bold))
                                        .frame(width: 26, height: 26)
                                        .background(theme.accent, in: Circle())
                                        .foregroundStyle(theme.ink)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Changer la photo de " + artist.name)
                            }
                            Text(artist.name).font(.ui(size: 12, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                            Text("\(artist.songCount) titres").font(.ui(size: 10)).foregroundStyle(theme.muted)
                        }
                        .frame(width: 100)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

// MARK: - Vos playlists en relief (carrousel 3D)

struct PlaylistCoverFlow: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var actions: SongActions
    @State private var position: Double = 0
    @State private var target = 0
    @GestureState private var drag: CGFloat = 0
    @State private var openMix: String? = nil

    var body: some View {
        let theme = store.theme
        let mixes = store.data.mixes
        let card: CGFloat = 200
        let spacing: CGFloat = 150
        let live = position - Double(drag / spacing)
        VStack(spacing: 8) {
            ZStack {
                ForEach(Array(mixes.enumerated()), id: \.element.id) { index, mix in
                    let distance = Double(index) - live
                    if abs(distance) <= 3.25 {
                        let depth: Double = abs(distance)
                        let sign: Double = distance > 0 ? 1 : (distance < 0 ? -1 : 0)
                        let turn: Double = -sign * min(34, depth * 29)
                        let shrink: CGFloat = CGFloat(1 - min(2, depth) * 0.075)
                        flowCard(mix, theme: theme, width: card, isCenter: index == target)
                            .scaleEffect(shrink)
                            .rotation3DEffect(.degrees(turn), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                            .offset(x: CGFloat(distance) * spacing, y: CGFloat(min(3, depth)) * 4)
                            .opacity(max(0.5, 1 - depth * 0.18))
                            .zIndex(10 - depth)
                            .onTapGesture {
                                if index == target { openMix = mix.id } else { select(index, count: mixes.count) }
                            }
                    }
                }
            }
            .frame(height: card + 74)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .updating($drag) { value, state, _ in state = value.translation.width }
                    .onEnded { value in
                        let moved = Double(-value.predictedEndTranslation.width / spacing)
                        position = position - Double(value.translation.width / spacing)
                        select(Int((Double(target) + moved).rounded()), count: mixes.count)
                    }
            )
            HStack(spacing: 18) {
                Button { select(target - 1, count: mixes.count) } label: { Image(systemName: "chevron.left") }.disabled(target <= 0)
                Text("\(min(target + 1, max(1, mixes.count))) / \(mixes.count)").font(.ui(size: 11).monospacedDigit()).foregroundStyle(theme.muted)
                Button { select(target + 1, count: mixes.count) } label: { Image(systemName: "chevron.right") }.disabled(target >= mixes.count - 1)
            }
            .font(.ui(size: 15, weight: .semibold))
            .foregroundStyle(theme.accent)
        }
        .navigationDestination(isPresented: Binding(get: { openMix != nil }, set: { if !$0 { openMix = nil } })) {
            if let id = openMix { PlaylistDetailView(mixID: id) }
        }
        .onAppear {
            target = min(target, max(0, mixes.count - 1))
            position = Double(target)
        }
    }

    private func select(_ index: Int, count: Int) {
        guard count > 0 else { return }
        target = max(0, min(count - 1, index))
        withAnimation(.easeOut(duration: 0.32)) { position = Double(target) }
    }

    private func flowCard(_ mix: Mix, theme: VeloursTheme, width: CGFloat, isCenter: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                CoverView(path: store.mixCover(mix), size: width, radius: 16)
                    .shadow(color: .black.opacity(0.45), radius: 16, y: 10)
                Button { player.play(store.items(mix.songIDs)) } label: {
                    Image(systemName: "play.fill")
                        .font(.ui(size: 16, weight: .bold))
                        .frame(width: 42, height: 42)
                        .background(theme.accent, in: Circle())
                        .foregroundStyle(theme.ink)
                        .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                }
                .buttonStyle(.plain)
                .padding(12)
                .opacity(isCenter ? 1 : 0)
                .accessibilityLabel("Écouter la playlist " + mix.name)
            }
            Text(mix.name).font(.ui(size: 15, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
            Text("\(mix.songIDs.count) titres").font(.ui(size: 11)).foregroundStyle(theme.muted)
        }
        .frame(width: width)
        .padding(10)
        .background(theme.panel.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contextMenu {
            Button { actions.editMix = MixEditRequest(mixID: mix.id) } label: { Label("Personnaliser la playlist", systemImage: "paintbrush") }
            Button { player.play(store.items(mix.songIDs), shuffled: true) } label: { Label("Aléatoire", systemImage: "shuffle") }
        }
    }
}

// MARK: - À redécouvrir, à votre rythme (grandes pochettes)

struct AlbumCarousel: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    let albums: [AlbumGroup]
    @Binding var tab: Int
    @State private var current: String? = nil
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let theme = store.theme
        let index = albums.firstIndex(where: { $0.id == current }) ?? 0
        // À l'horizontale, deux grandes pochettes côte à côte (et un bout de la suivante).
        let share: CGFloat = verticalSizeClass == .compact ? 0.42 : 0.82
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title: "À redécouvrir, à votre rythme")
                Button("Tous ↗") { tab = 3 }.font(.ui(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
            }
            HStack {
                Text(albums.isEmpty ? "0 album" : "\(index + 1) / \(albums.count)").font(.ui(size: 11).monospacedDigit()).foregroundStyle(theme.muted)
                Spacer()
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 30) }.disabled(index <= 0)
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 30) }.disabled(index >= albums.count - 1)
            }
            .font(.ui(size: 16, weight: .semibold))
            .foregroundStyle(theme.accent)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(albums) { album in
                        AlbumCarouselCard(album: album)
                            .containerRelativeFrame(.horizontal) { length, _ in length * share }
                            .id(album.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $current)
        }
    }

    private func move(_ direction: Int) {
        let index = albums.firstIndex(where: { $0.id == current }) ?? 0
        let next = max(0, min(albums.count - 1, index + direction))
        guard albums.indices.contains(next) else { return }
        withAnimation(.easeOut(duration: 0.23)) { current = albums[next].id }
    }
}

struct AlbumCarouselCard: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    let album: AlbumGroup

    var body: some View {
        let theme = store.theme
        NavigationLink { AlbumDetailView(albumID: album.id) } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomTrailing) {
                    CoverView(path: album.cover, radius: 16)
                        .shadow(color: .black.opacity(0.45), radius: 16, y: 10)
                    Button {
                        player.play(store.items(album.songIDs))
                        store.lastError = "Lecture de l’album « \(album.title) »"
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.ui(size: 19, weight: .bold))
                            .frame(width: 48, height: 48)
                            .background(theme.accent, in: Circle())
                            .foregroundStyle(theme.ink)
                            .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                    }
                    .buttonStyle(.plain)
                    .padding(14)
                    .accessibilityLabel("Écouter l’album " + album.title)
                }
                Text(album.title).font(.ui(size: 17, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1).padding(.top, 12)
                Text(album.artist).font(.ui(size: 12)).foregroundStyle(theme.muted).lineLimit(1).padding(.top, 3)
                Text("\(album.songIDs.count) TITRE" + (album.songIDs.count == 1 ? "" : "S")).font(.ui(size: 9, weight: .bold)).tracking(1.2).foregroundStyle(theme.accent).padding(.top, 8)
            }
            .padding(14)
            .background(theme.panel.opacity(0.9), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
