import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var importer: Importer
    @State private var showImporter = false
    @State private var askErase = false
    @State private var askRemoveClips = false
    @State private var sizes: (music: Int64, clips: Int64, covers: Int64) = (0, 0, 0)

    private func setting(_ keyPath: WritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(get: { store.settings[keyPath: keyPath] }, set: { value in store.updateSettings { $0[keyPath: keyPath] = value } })
    }

    var body: some View {
        let theme = store.theme
        Form {
            Section {
                NavigationLink { SyncView() } label: {
                    Label("Récupérer ma bibliothèque PC", systemImage: "wifi")
                }
                Button { showImporter = true } label: {
                    Label("Importer depuis Fichiers", systemImage: "folder")
                }
                Button { Task { await importer.importInbox() } } label: {
                    Label("Importer le dossier « À importer »", systemImage: "tray.and.arrow.down")
                }
            } header: {
                Text("Votre musique")
            } footer: {
                Text("Vous pouvez aussi déposer vos musiques dans Fichiers › Sur mon iPhone › Velours › À importer : elles sont ajoutées à l'ouverture de Velours.")
            }
            .listRowBackground(theme.panel)

            Section("Couleur d'accent") {
                HStack(spacing: 14) {
                    ForEach(VeloursTheme.accents, id: \.key) { accent in
                        Button { store.updateSettings { $0.accent = accent.key } } label: {
                            Circle()
                                .fill(Color(hex: accent.hex))
                                .frame(width: 38, height: 38)
                                .overlay(Circle().stroke(theme.text, lineWidth: store.settings.accent == accent.key ? 3 : 0))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(accent.name)
                    }
                }
                .padding(.vertical, 6)
                Picker("Fond", selection: Binding(get: { store.settings.background }, set: { value in store.updateSettings { $0.background = value } })) {
                    ForEach(VeloursTheme.backgrounds, id: \.key) { background in
                        Text(background.name).tag(background.key)
                    }
                }
                Toggle("Vinyle animé", isOn: setting(\.animateVinyl))
                Toggle("Couleurs de la pochette (halo, ambiance)", isOn: setting(\.coverAmbience))
                Toggle("Reprendre le style du PC à chaque récupération", isOn: setting(\.followPCStyle))
            }
            .listRowBackground(theme.panel)

            Section("Son") {
                NavigationLink { EqualizerView() } label: {
                    HStack {
                        Label("Égaliseur", systemImage: "slider.vertical.3")
                        Spacer()
                        Text(store.settings.equalizer.enabled ? "Activé" : "Désactivé").foregroundStyle(theme.muted)
                    }
                }
            }
            .listRowBackground(theme.panel)

            Section {
                LabeledContent("Titres", value: "\(store.songs.count)")
                LabeledContent("Clips vidéo", value: "\(store.clipSongs.count)")
                LabeledContent("Musiques", value: formatBytes(sizes.music))
                LabeledContent("Clips", value: formatBytes(sizes.clips))
                LabeledContent("Pochettes", value: formatBytes(sizes.covers))
                Button("Supprimer tous les clips vidéo de l'iPhone", role: .destructive) { askRemoveClips = true }
                Button("Tout effacer de l'iPhone", role: .destructive) { askErase = true }
            } header: {
                Text("Stockage")
            } footer: {
                Text("Effacer ne touche pas votre PC : une nouvelle récupération remet tout en place.")
            }
            .listRowBackground(theme.panel)

            Section {
                LabeledContent("Version", value: "Velours iPhone 1.0")
                Text("Les téléchargements YouTube et les clips se font sur Velours PC. Ensuite : Récupérer ma bibliothèque PC. Seuls les nouveaux fichiers sont copiés.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.muted)
            } header: {
                Text("À propos")
            }
            .listRowBackground(theme.panel)
        }
        .scrollContentBackground(.hidden)
        .background(theme.background.ignoresSafeArea())
        .navigationTitle("Réglages")
        .miniPlayer()
        .task { refreshSizes() }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await importer.importFiles(urls); refreshSizes() } }
        }
        .confirmationDialog("Supprimer tous les clips vidéo ?", isPresented: $askRemoveClips, titleVisibility: .visible) {
            Button("Supprimer les clips", role: .destructive) {
                player.closeClip(resumeMusic: false)
                store.removeAllClips()
                refreshSizes()
            }
        } message: {
            Text("Les musiques restent. Les clips reviendront à la prochaine récupération si l'option est cochée.")
        }
        .confirmationDialog("Tout effacer de l'iPhone ?", isPresented: $askErase, titleVisibility: .visible) {
            Button("Tout effacer", role: .destructive) {
                player.forget(Set(store.songs.map { $0.id }))
                store.eraseEverything()
                refreshSizes()
            }
        } message: {
            Text("Musiques, clips, pochettes et playlists sont retirés de l'iPhone. Vos réglages sont gardés.")
        }
    }

    private func refreshSizes() {
        sizes = (store.folderSize("Music"), store.folderSize("Clips"), store.folderSize("Covers"))
    }
}

// MARK: - Égaliseur (mêmes réglages que Velours PC)

struct EqualizerView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel

    static let labels = ["31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    static let presets: [(name: String, bass: Double, bands: [Double])] = [
        ("Plat", 0, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("Basses", 5, [5, 4, 3, 1, 0, 0, 0, 0, 0, 0]),
        ("Voix", 0, [-2, -1, 0, 2, 4, 4, 3, 1, 0, -1]),
        ("Rock", 2, [4, 3, 1, -1, -1, 1, 3, 4, 4, 3]),
        ("Électro", 4, [5, 4, 2, 0, -1, 1, 0, 2, 4, 5]),
        ("Douce nuit", 0, [2, 1, 0, 0, -1, -1, -2, -3, -4, -5])
    ]

    private func change(_ update: @escaping (inout EqualizerSettings) -> Void) {
        store.updateSettings { update(&$0.equalizer) }
        player.applyEqualizer()
    }

    private func value(_ keyPath: WritableKeyPath<EqualizerSettings, Double>) -> Binding<Double> {
        Binding(get: { store.settings.equalizer[keyPath: keyPath] }, set: { newValue in change { $0[keyPath: keyPath] = newValue } })
    }

    private func band(_ i: Int) -> Binding<Double> {
        Binding(get: { i < store.settings.equalizer.bands.count ? store.settings.equalizer.bands[i] : 0 },
                set: { newValue in change { settings in if i < settings.bands.count { settings.bands[i] = newValue } } })
    }

    var body: some View {
        let theme = store.theme
        let eq = store.settings.equalizer
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Toggle(isOn: Binding(get: { eq.enabled }, set: { on in change { $0.enabled = on } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Égaliseur").font(.display(22)).foregroundStyle(theme.text)
                        Text(eq.enabled ? "Activé sur toute la musique" : "Désactivé").font(.system(size: 13)).foregroundStyle(theme.muted)
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(EqualizerView.presets, id: \.name) { preset in
                            Button(preset.name) {
                                change { settings in
                                    settings.enabled = true
                                    settings.bass = preset.bass
                                    settings.bands = preset.bands
                                }
                            }
                            .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
                        }
                    }
                }

                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(0..<10, id: \.self) { i in
                        VStack(spacing: 6) {
                            Text(String(format: "%+.0f", eq.bands[i])).font(.system(size: 10).monospacedDigit()).foregroundStyle(theme.muted)
                            Slider(value: band(i), in: -12...12, step: 1)
                                .frame(width: 170)
                                .rotationEffect(.degrees(-90))
                                .frame(width: 30, height: 170)
                            Text(EqualizerView.labels[i]).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.text)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 12)
                .background(theme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .disabled(!eq.enabled)
                .opacity(eq.enabled ? 1 : 0.5)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Renfort de basses").foregroundStyle(theme.text)
                        Spacer()
                        Text(String(format: "+%.0f dB", eq.bass)).foregroundStyle(theme.muted).monospacedDigit()
                    }
                    Slider(value: value(\.bass), in: 0...12, step: 1)
                    HStack {
                        Text("Préampli").foregroundStyle(theme.text)
                        Spacer()
                        Text(String(format: "%+.0f dB", eq.preamp)).foregroundStyle(theme.muted).monospacedDigit()
                    }
                    Slider(value: value(\.preamp), in: -12...6, step: 1)
                }
                .disabled(!eq.enabled)
                .opacity(eq.enabled ? 1 : 0.5)

                Button("Réinitialiser") {
                    change { settings in
                        settings.bass = 0
                        settings.preamp = 0
                        settings.bands = Array(repeating: 0, count: 10)
                    }
                }
                .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
            }
            .padding(20)
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle("Égaliseur")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Récupérer ma bibliothèque PC

struct SyncView: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var sync: PCSync
    @EnvironmentObject var player: PlayerModel
    @State private var address = ""
    @State private var code = ""
    @State private var clips = true
    @FocusState private var focused: Bool

    var body: some View {
        let theme = store.theme
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    step(1, "Sur le PC, ouvrez Velours › Ma tablette (Transférer par Wi-Fi).", theme)
                    step(2, "Notez l'adresse du PC et le code à 6 chiffres affichés.", theme)
                    step(3, "Gardez l'iPhone sur le même Wi-Fi que le PC, puis lancez la récupération ci-dessous.", theme)
                }
                .padding(.vertical, 4)
            } header: {
                Text("Sur le PC")
            }
            .listRowBackground(theme.panel)

            Section {
                TextField("Adresse du PC (ex. 192.168.1.20)", text: $address)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focused)
                TextField("Code à 6 chiffres", text: $code)
                    .keyboardType(.numberPad)
                    .focused($focused)
                Toggle("Récupérer aussi les clips vidéo", isOn: $clips)
            } header: {
                Text("Sur l'iPhone")
            } footer: {
                Text("Vous pouvez aussi coller le lien complet affiché sur le PC dans le champ adresse. La première fois, iOS demande l'accès au réseau local : touchez Autoriser.")
            }
            .listRowBackground(theme.panel)

            Section {
                Button {
                    focused = false
                    sync.start(address: address, code: code, clips: clips, player: player)
                } label: {
                    HStack {
                        Spacer()
                        Label(sync.isRunning ? "Copie en cours…" : "Récupérer ma bibliothèque", systemImage: "arrow.down.circle.fill")
                            .font(.system(size: 17, weight: .semibold))
                        Spacer()
                    }
                }
                .disabled(sync.isRunning)
                if sync.isRunning {
                    Button(role: .destructive) { sync.cancel() } label: {
                        HStack { Spacer(); Text("Arrêter"); Spacer() }
                    }
                }
            }
            .listRowBackground(theme.panel)

            if sync.phase != .idle {
                Section("Progression") {
                    if sync.isRunning || sync.phase == .done {
                        ProgressView(value: min(1, max(0, sync.progress)))
                            .tint(theme.accent)
                    }
                    Text(sync.message)
                        .foregroundStyle(sync.phase == .failed ? Color(hex: 0xFFAA93) : theme.text)
                    if !sync.detail.isEmpty {
                        Text(sync.detail).font(.system(size: 13).monospacedDigit()).foregroundStyle(theme.muted)
                    }
                    if sync.isRunning {
                        Text("Gardez Velours ouvert et l'écran allumé pendant la copie.").font(.system(size: 13)).foregroundStyle(theme.muted)
                    }
                }
                .listRowBackground(theme.panel)
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.background.ignoresSafeArea())
        .navigationTitle("Ma bibliothèque PC")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if address.isEmpty { address = store.settings.lastAddress }
            clips = store.settings.syncClips
        }
    }

    private func step(_ number: Int, _ text: String, _ theme: VeloursTheme) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.ink)
                .frame(width: 24, height: 24)
                .background(theme.accent, in: Circle())
            Text(text).font(.system(size: 14)).foregroundStyle(theme.text)
        }
    }
}
