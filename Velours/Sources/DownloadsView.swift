import SwiftUI

// MARK: - Onglet Télécharger (page « Téléchargés récemment » de Velours PC)

struct DownloadsView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var remote: RemoteDownloads
    @EnvironmentObject var actions: SongActions
    @State private var showSearch = false
    @State private var showLinks = false
    @State private var selecting = false
    @State private var selection = Set<UUID>()

    var body: some View {
        let theme = store.theme
        let inbox = store.inboxSongs
        let jobs = remote.jobs
        List {
            VStack(alignment: .leading, spacing: 8) {
                Text("À CLASSER DANS VOS ALBUMS").font(.ui(size: 10, weight: .bold)).tracking(1.6).foregroundStyle(theme.accent)
                Text("Téléchargés récemment").font(.display(30)).foregroundStyle(theme.text)
                Text("\(inbox.count) titre(s) en attente · Les plus récents en premier. Ajoutez-les à un album pour les retrouver dans votre bibliothèque.")
                    .font(.ui(size: 13)).foregroundStyle(theme.muted)
            }
            .padding(.vertical, 6)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            pcCard(theme)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button { showSearch = true } label: { Label("Chercher une musique", systemImage: "magnifyingglass").frame(maxWidth: .infinity) }
                        .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
                    Button { showLinks = true } label: { Label("Lien YouTube", systemImage: "link").frame(maxWidth: .infinity) }
                        .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
                }
                VideoOptions()
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if !jobs.isEmpty {
                Section {
                    ForEach(jobs) { job in
                        JobRow(job: job)
                            .listRowBackground(theme.panel.opacity(0.85))
                            .swipeActions {
                                Button(role: .destructive) { remote.remove(job) } label: { Label(job.finished ? "Retirer" : "Annuler", systemImage: job.finished ? "trash" : "xmark") }
                            }
                            .contextMenu {
                                if !job.finished { Button(role: .destructive) { remote.cancel(job) } label: { Label("Annuler", systemImage: "xmark") } }
                                if let id = job.resultSong, let song = store.song(id) {
                                    Button { player.play([song]) } label: { Label("Écouter", systemImage: "play.fill") }
                                }
                                Button(role: .destructive) { remote.remove(job) } label: { Label("Retirer de la liste", systemImage: "trash") }
                            }
                    }
                } header: {
                    HStack {
                        Text("Téléchargements · \(remote.activeCount) en cours").font(.ui(size: 12, weight: .bold))
                        Spacer()
                        if jobs.contains(where: { $0.state == "failed" || $0.state == "cancelled" }) {
                            Button("Réessayer les échecs") { remote.retryFailed() }.font(.ui(size: 12, weight: .semibold))
                        }
                        if jobs.contains(where: { $0.finished }) {
                            Button("Effacer") { remote.clearFinished() }.font(.ui(size: 12, weight: .semibold)).padding(.leading, 8)
                        }
                    }
                    .foregroundStyle(theme.muted)
                }
            }

            Section {
                if inbox.isEmpty {
                    EmptyState(icon: "checkmark.circle", title: "Tous vos téléchargements sont classés",
                               text: "Vos prochains téléchargements apparaîtront ici. Sélectionnez un ou plusieurs titres, puis choisissez un album.")
                        .listRowBackground(Color.clear)
                } else {
                    HStack(spacing: 10) {
                        Button { player.play(inbox) } label: { Label("Tout écouter", systemImage: "play.fill").frame(maxWidth: .infinity) }
                            .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
                        Button { actions.albumSongs = SongSelectionRequest(songIDs: inbox.map { $0.id }) } label: {
                            Label("Classer tout", systemImage: "square.stack").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    SongList(songs: inbox, selection: selecting ? $selection : nil)
                }
            } header: {
                if !inbox.isEmpty { Text("À classer · \(inbox.count) titre(s)").font(.ui(size: 12, weight: .bold)).foregroundStyle(theme.muted) }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Télécharger")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !inbox.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selecting ? "OK" : "Sélectionner") { selecting.toggle(); selection.removeAll() }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(VeloursBackdrop())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selecting {
                SelectionBar(selection: $selection, ordered: inbox) { selecting = false }
            } else if player.displayed != nil {
                MiniPlayer().padding(.horizontal, 10).padding(.bottom, 6)
            }
        }
        .sheet(isPresented: $showSearch) { CatalogSearchView() }
        .sheet(isPresented: $showLinks) { LinksSheet() }
        .task { remote.wake() }
    }

    private func pcCard(_ theme: VeloursTheme) -> some View {
        let icon: String
        let tint: Color
        switch remote.link {
        case .online: icon = "desktopcomputer"; tint = theme.accent
        case .searching: icon = "wifi"; tint = theme.accent
        case .offline: icon = "wifi.slash"; tint = Color(hex: 0xFFAA93)
        default: icon = "link.badge.plus"; tint = theme.muted
        }
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.ui(size: 20, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(remote.link == .online ? "Velours PC connecté" : (remote.link == .searching ? "Recherche du PC…" : (remote.paired ? "Velours PC hors de portée" : "Relier l’iPhone à Velours PC")))
                    .font(.ui(size: 15, weight: .semibold)).foregroundStyle(theme.text)
                Text(remote.statusText).font(.ui(size: 12)).foregroundStyle(theme.muted)
                HStack(spacing: 14) {
                    if remote.paired {
                        Button("Réessayer") { remote.wake(); Task { _ = await remote.reachablePC() } }
                    }
                    NavigationLink("Récupérer ma bibliothèque PC") { SyncView() }
                }
                .font(.ui(size: 13, weight: .semibold))
                .foregroundStyle(theme.accent)
            }
        }
        .padding(14)
        .background(theme.panel.opacity(0.9), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// « Avec le clip vidéo » et sa qualité, mémorisés (comme sur Velours PC).
struct VideoOptions: View {
    @EnvironmentObject var store: LibraryStore

    var body: some View {
        let theme = store.theme
        HStack {
            Toggle(isOn: Binding(get: { store.settings.downloadVideos }, set: { value in store.updateSettings { $0.downloadVideos = value } })) {
                Label("Avec le clip vidéo", systemImage: "film").font(.ui(size: 14, weight: .semibold)).foregroundStyle(theme.text)
            }
            Picker("Qualité", selection: Binding(get: { store.settings.videoQuality >= 1080 ? 1080 : (store.settings.videoQuality >= 720 ? 720 : 480) },
                                                 set: { value in store.updateSettings { $0.videoQuality = value } })) {
                Text("1080p (HD)").tag(1080)
                Text("720p").tag(720)
                Text("480p").tag(480)
            }
            .labelsHidden()
            .disabled(!store.settings.downloadVideos)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(theme.panel.opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct JobRow: View {
    @EnvironmentObject var store: LibraryStore
    let job: DownloadJob

    var body: some View {
        let theme = store.theme
        let failed = job.state == "failed" || job.state == "cancelled"
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: job.kind == "clip" ? "film" : (job.kind == "link" ? "link" : "music.note"))
                    .foregroundStyle(theme.accent)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.label).font(.ui(size: 14, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                    Text(job.message).font(.ui(size: 12)).foregroundStyle(failed ? Color(hex: 0xFFAA93) : theme.muted).lineLimit(2)
                }
                Spacer(minLength: 4)
                if job.state == "done" {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accent)
                } else if job.video && job.kind != "clip" {
                    Text("CLIP").font(.ui(size: 9, weight: .heavy))
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(theme.accent.opacity(0.18), in: Capsule())
                        .foregroundStyle(theme.accent)
                }
            }
            if !job.finished {
                if job.percent >= 0 {
                    ProgressView(value: min(100, job.percent), total: 100).tint(theme.accent)
                } else if job.state != "waiting" {
                    ProgressView().progressViewStyle(.linear).tint(theme.accent)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Lien YouTube (jusqu'à 100 liens, un par ligne)

struct LinksSheet: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var remote: RemoteDownloads
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        let theme = store.theme
        let parsed = YouTubeLinks.parse(text)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Plusieurs liens. Une seule file.").font(.display(26)).foregroundStyle(theme.text)
                    Text("Collez jusqu’à 100 liens de vidéos YouTube, un par ligne. Velours PC les télécharge, puis la musique (et son clip si vous le cochez) arrive sur l’iPhone, dans « Téléchargés récemment ».")
                        .font(.ui(size: 13)).foregroundStyle(theme.muted)
                    Text("LIENS YOUTUBE").font(.ui(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(theme.accent)
                    TextEditor(text: $text)
                        .font(.ui(size: 14))
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 150)
                        .padding(8)
                        .background(theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    HStack {
                        Button {
                            if let pasted = UIPasteboard.general.string { text = text.isEmpty ? pasted : text + "\n" + pasted }
                        } label: { Label("Coller", systemImage: "doc.on.clipboard") }
                        .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
                        Spacer()
                        Text("\(parsed.links.count) lien(s)" + (parsed.invalid > 0 ? " · \(parsed.invalid) ignoré(s)" : ""))
                            .font(.ui(size: 12)).foregroundStyle(theme.muted)
                    }
                    VideoOptions()
                    Button {
                        remote.addLinks(parsed.links, video: store.settings.downloadVideos, quality: store.settings.videoQuality)
                        dismiss()
                    } label: {
                        Label("Télécharger la liste", systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
                    .disabled(parsed.links.isEmpty)
                    .opacity(parsed.links.isEmpty ? 0.5 : 1)
                    Text(remote.statusText).font(.ui(size: 11)).foregroundStyle(theme.muted)
                }
                .padding(22)
            }
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("Lien YouTube")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
    }
}

// MARK: - Chercher une musique (catalogue : titre, album ou artiste)

@MainActor
final class CatalogSelection: ObservableObject {
    @Published var chosen: [String: CatalogItem] = [:]
    @Published var order: [String] = []

    func toggle(_ item: CatalogItem) {
        if chosen[item.id] != nil {
            chosen[item.id] = nil
            order.removeAll { $0 == item.id }
        } else if order.count < 100 {
            chosen[item.id] = item
            order.append(item.id)
        }
    }

    func selectAll(_ items: [CatalogItem]) {
        for item in items where item.kind == "song" && chosen[item.id] == nil && order.count < 100 {
            chosen[item.id] = item
            order.append(item.id)
        }
    }

    var items: [CatalogItem] { order.compactMap { chosen[$0] } }
}

struct CatalogSearchView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var remote: RemoteDownloads
    @Environment(\.dismiss) private var dismiss
    @StateObject private var selection = CatalogSelection()
    @State private var query = ""
    @State private var mode = "title"
    @State private var country = "FR"
    @State private var page: CatalogPage? = nil
    @State private var busy = false
    @State private var error: String? = nil
    @FocusState private var focused: Bool

    var body: some View {
        let theme = store.theme
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Votre musique, sans copier de liens.").font(.display(24)).foregroundStyle(theme.text)
                        Text("Recherchez un titre, un album ou un artiste. Pour un album, choisissez les pistes à télécharger. Velours PC s’en occupe, puis tout arrive sur l’iPhone.")
                            .font(.ui(size: 13)).foregroundStyle(theme.muted)
                        HStack {
                            TextField("Titre, album ou artiste", text: $query)
                                .focused($focused)
                                .submitLabel(.search)
                                .onSubmit { find() }
                                .padding(12)
                                .background(theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            Button { find() } label: {
                                Image(systemName: "magnifyingglass").font(.ui(size: 17, weight: .bold)).frame(width: 46, height: 46)
                                    .background(theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous)).foregroundStyle(theme.ink)
                            }
                            .buttonStyle(.plain)
                        }
                        Picker("Type", selection: $mode) {
                            Text("Un titre").tag("title")
                            Text("Un album").tag("album")
                            Text("Un artiste").tag("artist")
                        }
                        .pickerStyle(.segmented)
                        Picker("Catalogue", selection: $country) {
                            ForEach(MusicCatalogue.countries, id: \.key) { Text($0.name).tag($0.key) }
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if busy {
                    HStack { Spacer(); ProgressView().tint(theme.accent); Spacer() }.listRowBackground(Color.clear)
                }
                if let error = error {
                    Text(error).font(.ui(size: 13)).foregroundStyle(Color(hex: 0xFFAA93)).listRowBackground(Color.clear)
                }
                if let page = page {
                    CatalogResults(page: page)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("Chercher une musique")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: CatalogItem.self) { item in CatalogPageView(item: item) }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) { CatalogDownloadBar { dismiss() } }
        }
        .environmentObject(selection)
        .onAppear { focused = true }
    }

    private func find() {
        focused = false
        busy = true
        error = nil
        let text = query, kind = mode, catalogue = country
        Task {
            do { page = try await MusicCatalogue.search(text, mode: kind, country: catalogue) }
            catch { self.error = "Erreur de recherche : " + (PCSync.explain(error)) }
            busy = false
        }
    }
}

struct CatalogPageView: View {
    @EnvironmentObject var store: LibraryStore
    let item: CatalogItem
    @State private var page: CatalogPage? = nil
    @State private var error: String? = nil

    var body: some View {
        let theme = store.theme
        List {
            if let page = page {
                CatalogResults(page: page)
            } else if let error = error {
                Text(error).foregroundStyle(Color(hex: 0xFFAA93)).listRowBackground(Color.clear)
            } else {
                HStack { Spacer(); ProgressView().tint(theme.accent); Spacer() }.listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) { CatalogDownloadBar(onDone: nil) }
        .task {
            do { page = try await MusicCatalogue.open(item) }
            catch { self.error = "Erreur de recherche : " + PCSync.explain(error) }
        }
    }
}

struct CatalogResults: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var selection: CatalogSelection
    let page: CatalogPage

    var body: some View {
        let theme = store.theme
        Section {
            if page.items.isEmpty {
                Text("Aucun résultat. Essayez un autre nom ou le catalogue Japon.").font(.ui(size: 13)).foregroundStyle(theme.muted).listRowBackground(Color.clear)
            }
            ForEach(page.items) { item in
                if item.kind == "song" {
                    Button { selection.toggle(item) } label: { row(item, theme) }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                } else {
                    NavigationLink(value: item) { row(item, theme) }
                        .listRowBackground(Color.clear)
                }
            }
        } header: {
            VStack(alignment: .leading, spacing: 4) {
                Text(page.heading).font(.ui(size: 15, weight: .semibold)).foregroundStyle(theme.text)
                HStack {
                    Text("\(page.items.count) résultat(s) · Catalogue " + (MusicCatalogue.countries.first(where: { $0.key == page.country })?.name ?? page.country)
                         + (page.expected > page.items.count ? " · Album partiellement référencé (\(page.items.count) / \(page.expected))" : ""))
                        .font(.ui(size: 11)).foregroundStyle(theme.muted)
                    Spacer()
                    if page.items.contains(where: { $0.kind == "song" }) {
                        Button("Tout sélectionner") { selection.selectAll(page.items) }.font(.ui(size: 12, weight: .semibold)).foregroundStyle(theme.accent)
                    }
                }
            }
            .textCase(nil)
        }
    }

    private func row(_ item: CatalogItem, _ theme: VeloursTheme) -> some View {
        let chosen = selection.chosen[item.id] != nil
        let present = item.kind == "song" && store.data.songs.contains(where: {
            $0.catalogIdentity == item.country + ":" + item.id || ($0.title.velourKey == item.title.velourKey && $0.artist.velourKey == item.artist.velourKey)
        })
        return HStack(spacing: 12) {
            if item.kind == "song" {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.ui(size: 22))
                    .foregroundStyle(chosen ? theme.accent : theme.muted)
            }
            AsyncImage(url: item.artwork.flatMap { URL(string: $0) }) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: item.kind == "artist" ? "person.fill" : "music.note").foregroundStyle(theme.accent.opacity(0.7))
            }
            .frame(width: 48, height: 48)
            .background(theme.card)
            .clipShape(RoundedRectangle(cornerRadius: item.kind == "artist" ? 24 : 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text((item.kind == "song" && item.trackNumber > 0 ? "\(item.trackNumber). " : "") + item.title)
                    .font(.ui(size: 15, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                HStack(spacing: 6) {
                    if present {
                        Text("DÉJÀ LÀ").font(.ui(size: 9, weight: .heavy))
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(theme.accent.opacity(0.18), in: Capsule())
                            .foregroundStyle(theme.accent)
                    }
                    Text(item.line).font(.ui(size: 12)).foregroundStyle(theme.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if item.kind == "song" && item.durationMs > 0 {
                Text(formatTime(Double(item.durationMs) / 1000)).font(.ui(size: 12).monospacedDigit()).foregroundStyle(theme.muted)
            }
        }
        .contentShape(Rectangle())
        .padding(.vertical, 3)
    }
}

struct CatalogDownloadBar: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var remote: RemoteDownloads
    @EnvironmentObject var selection: CatalogSelection
    var onDone: (() -> Void)?

    var body: some View {
        let theme = store.theme
        let count = selection.order.count
        if count > 0 {
            VStack(spacing: 10) {
                VideoOptions()
                Button {
                    remote.addCatalog(selection.items, video: store.settings.downloadVideos, quality: store.settings.videoQuality)
                    selection.chosen.removeAll()
                    selection.order.removeAll()
                    onDone?()
                } label: {
                    Label("Télécharger \(count) titre(s)", systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
                Text("\(count) titre(s) sélectionné(s) / 100").font(.ui(size: 11)).foregroundStyle(theme.muted)
            }
            .padding(14)
            .background(.ultraThinMaterial)
        }
    }
}
