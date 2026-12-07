import SwiftUI
import AVKit

/// Grande vue « En écoute » : vinyle animé, ou clip vidéo intégré avec halo aux couleurs de la pochette.
struct NowPlayingView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var actions: SongActions
    @EnvironmentObject var remote: RemoteDownloads
    @Environment(\.dismiss) private var dismiss
    @State private var glow: Color = .clear
    @State private var dragging = false
    @State private var dragValue: Double = 0
    @State private var showQueue = false
    @State private var showEqualizer = false
    @State private var showPlaylist = false
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        let theme = store.theme
        let song = player.displayed
        ZStack {
            backdrop(theme)
            if verticalSizeClass == .compact {
                landscape(theme, song)
            } else {
                VStack(spacing: 18) {
                    topBar(theme)
                    Spacer(minLength: 0)
                    stage(song)
                    Spacer(minLength: 0)
                    info(theme, song)
                    progress(theme)
                    controls(theme)
                    SystemVolumeView(tint: theme.accentUI)
                        .frame(height: 30)
                        .padding(.horizontal, 4)
                    bottomBar(theme, song)
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 10)
            }
        }
        .coverGlow(song?.cover, into: $glow)
        .modifier(SongActionHost(active: true))
        .sheet(isPresented: $showQueue) { QueueView() }
        .sheet(isPresented: $showEqualizer) { NavigationStack { EqualizerView() } }
        .sheet(isPresented: $showPlaylist) {
            if let song = song { PlaylistPicker(songIDs: [song.id]) }
        }
        .fullScreenCover(isPresented: $player.clipFullscreen) { fullscreen }
    }

    // MARK: À l'horizontale : le disque (ou le clip) à gauche, les commandes à droite

    private func landscape(_ theme: VeloursTheme, _ song: Song?) -> some View {
        GeometryReader { proxy in
            let panel = min(420, max(290, proxy.size.width * (player.isClipActive ? 0.40 : 0.47)))
            HStack(spacing: 26) {
                stage(song)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 10) {
                    topBar(theme)
                    Spacer(minLength: 0)
                    info(theme, song, compact: true)
                    progress(theme)
                    controls(theme, compact: true)
                    SystemVolumeView(tint: theme.accentUI)
                        .frame(height: 26)
                        .padding(.horizontal, 4)
                    bottomBar(theme, song)
                }
                .frame(width: panel)
                .frame(maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }

    // MARK: Fond : couleur de la pochette qui diffuse depuis le haut

    private func backdrop(_ theme: VeloursTheme) -> some View {
        ZStack {
            VeloursBackdrop(eclipse: false)
            RadialGradient(colors: [glow.opacity(0.42), glow.opacity(0.1), .clear], center: .top, startRadius: 20, endRadius: 560)
                .opacity(store.settings.coverAmbience ? 1 : 0.5)
            LinearGradient(colors: [.clear, theme.background.opacity(0.85)], startPoint: .center, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: max(0.5, min(6, store.settings.lightTransition))), value: glow)
    }

    private func topBar(_ theme: VeloursTheme) -> some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.ui(size: 18, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(theme.text.opacity(0.08), in: Circle())
            }
            Spacer()
            Text(player.isClipActive ? "CLIP VIDÉO" : "EN ÉCOUTE")
                .font(.ui(size: 12, weight: .bold))
                .tracking(1.6)
                .foregroundStyle(theme.muted)
            Spacer()
            Menu {
                if let song = player.displayed {
                    Button { actions.editSong = song } label: { Label("Modifier le titre et sa pochette", systemImage: "pencil") }
                    Button { showPlaylist = true } label: { Label("Ajouter à une playlist…", systemImage: "music.note.list") }
                    Button { actions.albumSongs = SongSelectionRequest(songIDs: [song.id]) } label: { Label("Ajouter à un album…", systemImage: "square.stack") }
                    Button { store.toggleFavorite(song.id) } label: { Label("Favori", systemImage: "heart") }
                    if !store.hasClip(song) {
                        Button { remote.requestClip(for: song) } label: { Label("Télécharger le clip vidéo (par le PC)", systemImage: "arrow.down.circle") }
                    }
                }
                Button { showEqualizer = true } label: { Label("Égaliseur", systemImage: "slider.vertical.3") }
                Button { showQueue = true } label: { Label("File de lecture", systemImage: "list.bullet") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.ui(size: 18, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(theme.text.opacity(0.08), in: Circle())
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.text)
    }

    // MARK: Vinyle ou clip

    @ViewBuilder
    private func stage(_ song: Song?) -> some View {
        if player.isClipActive, let clipPlayer = player.clipPlayer {
            ZStack {
                RoundedRectangle(cornerRadius: 40, style: .continuous)
                    .fill(RadialGradient(colors: [glow.opacity(0.6), glow.opacity(0)], center: .center, startRadius: 40, endRadius: 280))
                    .padding(-34)
                    .blur(radius: 12)
                    .allowsHitTesting(false)
                ClipLayerView(player: clipPlayer)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(glow.opacity(0.5), lineWidth: 1))
                    .shadow(color: glow.opacity(0.4), radius: 26)
                    .onTapGesture(count: 2) { player.clipFullscreen = true }
                    .onTapGesture { player.toggleClip() }
                if !player.clipPlaying {
                    Image(systemName: "play.circle.fill")
                        .font(.ui(size: 64))
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(radius: 10)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity)
        } else {
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height, 420)
                let extra: CGFloat = 90
                ZStack {
                    if store.settings.eclipseBackground {
                        EclipseLayer(placement: .around(CGPoint(x: (proxy.size.width + extra * 2) / 2, y: (proxy.size.height + extra * 2) / 2), side * 0.44))
                            .frame(width: proxy.size.width + extra * 2, height: proxy.size.height + extra * 2)
                    }
                    VinylDeck(coverPath: song?.cover)
                        .frame(width: side, height: side)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func info(_ theme: VeloursTheme, _ song: Song?, compact: Bool = false) -> some View {
        let favorite = song.flatMap { store.song($0.id)?.favorite } ?? false
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: compact ? 2 : 4) {
                Text(song?.title ?? "Rien en lecture")
                    .font(.display(compact ? 23 : 27))
                    .foregroundStyle(theme.text)
                    .lineLimit(compact ? 1 : 2)
                Text(song.map { $0.artist + " · " + $0.album } ?? "Choisissez un titre dans votre bibliothèque")
                    .font(.ui(size: 15))
                    .foregroundStyle(theme.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let song = song {
                Button { store.toggleFavorite(song.id) } label: {
                    Image(systemName: favorite ? "heart.fill" : "heart")
                        .font(.ui(size: 24))
                        .foregroundStyle(favorite ? theme.accent : theme.text)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func progress(_ theme: VeloursTheme) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let total = max(1, player.duration)
            let current = dragging ? dragValue : min(total, player.position())
            VStack(spacing: 2) {
                Slider(value: Binding(get: { current }, set: { dragValue = $0 }), in: 0...total, onEditingChanged: { editing in
                    if editing {
                        dragValue = current
                        dragging = true
                    } else {
                        player.seek(to: dragValue)
                        dragging = false
                    }
                })
                HStack {
                    Text(formatTime(current))
                    Spacer()
                    Text("-" + formatTime(max(0, total - current)))
                }
                .font(.ui(size: 12).monospacedDigit())
                .foregroundStyle(theme.muted)
            }
        }
    }

    private func controls(_ theme: VeloursTheme, compact: Bool = false) -> some View {
        let big: CGFloat = compact ? 64 : 80
        let side: CGFloat = compact ? 46 : 54
        return HStack {
            Button { player.toggleShuffle() } label: {
                Image(systemName: "shuffle")
                    .font(.ui(size: 19, weight: .semibold))
                    .foregroundStyle(player.shuffle ? theme.accent : theme.muted)
                    .frame(width: 44, height: 44)
            }
            Spacer()
            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.ui(size: compact ? 24 : 28)).frame(width: side, height: side)
            }
            Spacer()
            Button { player.toggle() } label: {
                Image(systemName: player.anyPlaying ? "pause.fill" : "play.fill")
                    .font(.ui(size: compact ? 26 : 32, weight: .bold))
                    .foregroundStyle(theme.ink)
                    .frame(width: big, height: big)
                    .background(theme.accent, in: Circle())
                    .shadow(color: theme.accent.opacity(0.35), radius: 16)
            }
            Spacer()
            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.ui(size: compact ? 24 : 28)).frame(width: side, height: side)
            }
            Spacer()
            Button { player.cycleRepeat() } label: {
                Image(systemName: player.repeatMode == 2 ? "repeat.1" : "repeat")
                    .font(.ui(size: 19, weight: .semibold))
                    .foregroundStyle(player.repeatMode > 0 ? theme.accent : theme.muted)
                    .frame(width: 44, height: 44)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(theme.text)
    }

    private func bottomBar(_ theme: VeloursTheme, _ song: Song?) -> some View {
        HStack(spacing: 10) {
            RoutePickerView(tint: UIColor(theme.text), active: theme.accentUI)
                .frame(width: 40, height: 40)
            Spacer()
            if player.isClipActive {
                Button { player.clipFullscreen = true } label: {
                    Label("Plein écran", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
                Button { player.closeClip(resumeMusic: true) } label: {
                    Label("Musique", systemImage: "opticaldisc")
                }
                .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
            } else if let song = song, store.hasClip(song) {
                Button { player.openClip(song) } label: {
                    Label("Regarder le clip", systemImage: "play.rectangle.fill")
                }
                .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
            }
            Spacer()
            Button { showQueue = true } label: {
                Image(systemName: "list.bullet").font(.ui(size: 19, weight: .semibold)).frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.text)
        }
    }

    // MARK: Plein écran natif (image dans l'image, AirPlay)

    @ViewBuilder
    private var fullscreen: some View {
        if let clipPlayer = player.clipPlayer {
            ZStack(alignment: .topLeading) {
                FullscreenVideoView(player: clipPlayer)
                    .ignoresSafeArea()
                Button { player.clipFullscreen = false } label: {
                    Image(systemName: "xmark")
                        .font(.ui(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .padding(16)
            }
            .background(Color.black.ignoresSafeArea())
            .onAppear { AppDelegate.setLandscape(true) }
            .onDisappear { AppDelegate.setLandscape(false) }
        } else {
            Color.black.ignoresSafeArea().onAppear { player.clipFullscreen = false }
        }
    }
}

struct QueueView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let theme = store.theme
        let songs = player.queueSongs
        NavigationStack {
            List {
                if let current = player.current {
                    Section("En cours") {
                        SongRow(song: current).listRowBackground(theme.panel)
                    }
                }
                Section("À suivre") {
                    if player.upNext.isEmpty {
                        Text("Fin de la file de lecture.").foregroundStyle(theme.muted).listRowBackground(theme.panel)
                    }
                    ForEach(Array(songs.enumerated()), id: \.offset) { offset, song in
                        if offset > player.index {
                            Button { player.jump(to: offset) } label: { SongRow(song: song) }
                                .buttonStyle(.plain)
                                .listRowBackground(theme.panel)
                                .swipeActions {
                                    Button(role: .destructive) { player.removeFromQueue(song.id) } label: { Label("Retirer", systemImage: "minus.circle") }
                                }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.background)
            .navigationTitle("File de lecture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
