import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Demandes d'édition (ouvertes depuis n'importe quelle page)

struct SongSelectionRequest: Identifiable { let id = UUID(); let songIDs: [UUID] }
struct MixEditRequest: Identifiable { let id = UUID(); let mixID: String?; var songIDs: [UUID] = [] }
struct ArtistRequest: Identifiable { let id = UUID(); let name: String }

// MARK: - Portrait d'artiste (photo ou initiales, comme Velours PC)

struct ArtistPortrait: View {
    @EnvironmentObject var store: LibraryStore
    let name: String
    var size: CGFloat = 84
    var image: String? = nil
    var useStored = true

    var body: some View {
        let path = useStored ? (image ?? store.artistImage(name)) : image
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(hex: 0x453C57), Color(hex: 0x161B24)], startPoint: .topLeading, endPoint: .bottomTrailing))
            if path == nil {
                Text(artistInitials(name))
                    .font(.display(size * 0.29))
                    .foregroundStyle(store.theme.text)
            } else {
                CoverView(path: path, size: size, radius: size / 2)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(store.theme.line, lineWidth: 1.5))
    }
}

// MARK: - Choix d'une image (Photos ou Fichiers)

struct CoverPicker: View {
    @EnvironmentObject var store: LibraryStore
    @Binding var cover: String?
    var round = false
    var artistName: String? = nil
    var removeLabel = "Retirer la pochette"
    @State private var item: PhotosPickerItem? = nil
    @State private var showFiles = false
    @State private var working = false

    var body: some View {
        let theme = store.theme
        VStack(spacing: 14) {
            ZStack {
                if let name = artistName {
                    ArtistPortrait(name: name, size: 150, image: cover, useStored: false)
                } else {
                    CoverView(path: cover, size: 170, radius: round ? 85 : 18)
                        .shadow(color: .black.opacity(0.4), radius: 14, y: 8)
                }
                if working { ProgressView().tint(theme.accent) }
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                PhotosPicker(selection: $item, matching: .images) {
                    Label("Choisir une image…", systemImage: "photo.on.rectangle")
                }
                .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink))
                Button { showFiles = true } label: { Label("Fichiers", systemImage: "folder") }
                    .buttonStyle(AccentButtonStyle(accent: theme.accent, ink: theme.ink, filled: false))
            }
            if cover != nil {
                Button(removeLabel, role: .destructive) { cover = nil }
                    .font(.ui(size: 14, weight: .semibold))
            }
        }
        .onChange(of: item) { _, newItem in
            guard let newItem = newItem else { return }
            working = true
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    if let saved = store.saveCoverImage(image) { cover = saved }
                }
                working = false
                item = nil
            }
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), let image = UIImage(data: data), let saved = store.saveCoverImage(image) {
                cover = saved
            }
        }
    }
}

/// Champ de saisie façon Velours (étiquette en capitales).
struct VeloursField: View {
    @EnvironmentObject var store: LibraryStore
    let label: String
    @Binding var text: String
    var multiline = false

    var body: some View {
        let theme = store.theme
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.ui(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(theme.accent)
            Group {
                if multiline {
                    TextField(label.capitalized, text: $text, axis: .vertical).lineLimit(2...5)
                } else {
                    TextField(label.capitalized, text: $text)
                }
            }
            .font(.ui(size: 16))
            .foregroundStyle(theme.text)
            .padding(12)
            .background(theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

/// Fenêtre d'édition commune (titre, texte, contenu, boutons).
struct EditorSheet<Content: View>: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let title: String
    let headline: String
    let subtitle: String
    let saveLabel: String
    var canSave: Bool = true
    let onSave: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        let theme = store.theme
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(headline).font(.display(26)).foregroundStyle(theme.text)
                    Text(subtitle).font(.ui(size: 13)).foregroundStyle(theme.muted)
                    content()
                }
                .padding(22)
            }
            .background(theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveLabel) { onSave(); dismiss() }.disabled(!canSave).fontWeight(.semibold)
                }
            }
        }
    }
}

// MARK: - Modifier le titre et sa pochette

struct EditSongSheet: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    let songID: UUID
    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var cover: String? = nil
    @State private var ready = false

    var body: some View {
        EditorSheet(title: "Personnaliser le morceau", headline: "Les détails font la différence",
                    subtitle: "Ces informations sont enregistrées dans Velours. Le fichier audio reste intact.",
                    saveLabel: "Enregistrer", canSave: !title.trimmingCharacters(in: .whitespaces).isEmpty) {
            store.editSong(songID, title: title, artist: artist, album: album, cover: cover)
            player.updateNowPlaying()
        } content: {
            CoverPicker(cover: $cover)
            VeloursField(label: "TITRE", text: $title)
            VeloursField(label: "ARTISTE", text: $artist)
            VeloursField(label: "ALBUM", text: $album)
        }
        .onAppear {
            guard !ready, let song = store.song(songID) else { return }
            title = song.title; artist = song.artist; album = song.album; cover = song.cover
            ready = true
        }
    }
}

// MARK: - Créer ou personnaliser une playlist

struct EditMixSheet: View {
    @EnvironmentObject var store: LibraryStore
    let request: MixEditRequest
    @State private var name = ""
    @State private var details = ""
    @State private var cover: String? = nil
    @State private var ready = false

    var body: some View {
        let create = request.mixID == nil
        EditorSheet(title: create ? "Créer une playlist" : "Personnaliser la playlist",
                    headline: create ? "Une nouvelle ambiance" : "À votre image",
                    subtitle: "Nom, description et pochette : faites-en votre playlist.",
                    saveLabel: create ? "Créer" : "Enregistrer", canSave: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
            let id = store.updateMix(request.mixID, name: name, details: details, cover: cover)
            if !request.songIDs.isEmpty { store.add(request.songIDs, toMix: id) }
        } content: {
            CoverPicker(cover: $cover)
            VeloursField(label: "NOM DE LA PLAYLIST", text: $name)
            VeloursField(label: "DESCRIPTION", text: $details, multiline: true)
        }
        .onAppear {
            guard !ready else { return }
            if let id = request.mixID, let mix = store.mix(id) { name = mix.name; details = mix.details; cover = mix.cover }
            ready = true
        }
    }
}

// MARK: - Albums personnels

struct CreateAlbumSheet: View {
    @EnvironmentObject var store: LibraryStore
    let request: SongSelectionRequest
    @State private var title = ""
    @State private var artist = "Artiste inconnu"
    @State private var cover: String? = nil

    var body: some View {
        EditorSheet(title: "Créer un album", headline: "Votre nouvel album",
                    subtitle: request.songIDs.isEmpty ? "Créez un disque personnel, même sans titre. Vos fichiers restent inchangés." :
                        "\(request.songIDs.count) titre(s) seront ajoutés à cet album. Vos fichiers restent inchangés.",
                    saveLabel: "Créer", canSave: !title.trimmingCharacters(in: .whitespaces).isEmpty) {
            _ = store.createAlbum(title: title, artist: artist, cover: cover, songs: request.songIDs)
        } content: {
            CoverPicker(cover: $cover)
            VeloursField(label: "NOM DE L’ALBUM", text: $title)
            VeloursField(label: "ARTISTE", text: $artist)
        }
        .onAppear {
            if let first = request.songIDs.first.flatMap({ store.song($0) }), artist == "Artiste inconnu" { artist = first.artist; cover = cover ?? first.cover }
        }
    }
}

struct AlbumChooserSheet: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var actions: SongActions
    @Environment(\.dismiss) private var dismiss
    let request: SongSelectionRequest

    var body: some View {
        let theme = store.theme
        NavigationStack {
            List {
                Section {
                    Button {
                        let ids = request.songIDs
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 450_000_000)
                            actions.createAlbum = SongSelectionRequest(songIDs: ids)
                        }
                    } label: {
                        Label("Créer un nouvel album avec ces titres", systemImage: "plus.circle.fill").foregroundStyle(theme.accent)
                    }
                } footer: {
                    Text("\(request.songIDs.count) titre(s) sélectionné(s). Les morceaux sont déplacés dans l’album choisi, sans modifier les fichiers audio.")
                }
                .listRowBackground(theme.panel)
                Section("Vos albums") {
                    ForEach(store.albums) { album in
                        Button {
                            let added = store.addToAlbum(album, songs: request.songIDs)
                            store.lastError = "\(added) titre(s) ajouté(s) à « \(album.title) »."
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                CoverView(path: album.cover, size: 46, radius: 8)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(album.title).font(.ui(size: 15, weight: .semibold)).foregroundStyle(theme.text).lineLimit(1)
                                    Text(album.artist + " · \(album.songIDs.count) titre(s)").font(.ui(size: 12)).foregroundStyle(theme.muted).lineLimit(1)
                                }
                            }
                        }
                    }
                }
                .listRowBackground(theme.panel)
            }
            .scrollContentBackground(.hidden)
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("Ajouter à un album")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct EditAlbumSheet: View {
    @EnvironmentObject var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    let album: AlbumGroup
    @State private var title = ""
    @State private var artist = ""
    @State private var cover: String? = nil
    @State private var ready = false
    @State private var askHide = false

    var body: some View {
        EditorSheet(title: "Personnaliser l’album", headline: "Un album à votre image",
                    subtitle: "Nom, artiste et pochette s’appliquent à tous ses titres. Vos fichiers restent inchangés.",
                    saveLabel: "Enregistrer", canSave: !title.trimmingCharacters(in: .whitespaces).isEmpty) {
            store.editAlbum(album, title: title, artist: artist, cover: cover)
        } content: {
            CoverPicker(cover: $cover)
            VeloursField(label: "NOM DE L’ALBUM", text: $title)
            VeloursField(label: "ARTISTE", text: $artist)
            Button(role: .destructive) { askHide = true } label: {
                Label("Supprimer l’album", systemImage: "trash").frame(maxWidth: .infinity)
            }
            .padding(.top, 8)
        }
        .onAppear {
            guard !ready else { return }
            title = album.title; artist = album.artist; cover = album.cover
            ready = true
        }
        .confirmationDialog("Supprimer cet album ?", isPresented: $askHide, titleVisibility: .visible) {
            Button("Supprimer l’album", role: .destructive) { store.hideAlbum(album); dismiss() }
        } message: {
            Text("L’album disparaît de vos albums. Ses titres restent dans votre bibliothèque. Vous pourrez le restaurer.")
        }
    }
}

// MARK: - Photo d'un artiste

struct ArtistPhotoSheet: View {
    @EnvironmentObject var store: LibraryStore
    let request: ArtistRequest
    @State private var image: String? = nil
    @State private var ready = false

    var body: some View {
        EditorSheet(title: "Photo de l’artiste", headline: request.name,
                    subtitle: "Une photo personnelle pour sa bulle sur l’accueil.", saveLabel: "Enregistrer") {
            store.setArtistImage(request.name, image)
            store.lastError = "Photo de \(request.name) enregistrée."
        } content: {
            CoverPicker(cover: $image, round: true, artistName: request.name, removeLabel: "Revenir aux initiales")
        }
        .onAppear {
            guard !ready else { return }
            image = store.artistImage(request.name)
            ready = true
        }
    }
}

// MARK: - Sélection de plusieurs titres

struct SelectionBar: View {
    @EnvironmentObject var store: LibraryStore
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var actions: SongActions
    @Binding var selection: Set<UUID>
    let ordered: [Song]
    var onDone: () -> Void

    var body: some View {
        let theme = store.theme
        let ids = ordered.map { $0.id }.filter { selection.contains($0) }
        VStack(spacing: 10) {
            HStack {
                Text(selection.isEmpty ? "Touchez les titres à sélectionner" : "\(selection.count) titre(s) sélectionné(s)")
                    .font(.ui(size: 13, weight: .semibold)).foregroundStyle(theme.text)
                Spacer()
                Button(selection.count == ordered.count ? "Désélectionner" : "Tout sélectionner") {
                    if selection.count == ordered.count { selection.removeAll() } else { selection = Set(ordered.map { $0.id }) }
                }
                .font(.ui(size: 13, weight: .semibold))
            }
            HStack(spacing: 8) {
                bar("Écouter", "play.fill") { player.play(ordered.filter { selection.contains($0.id) }) }
                bar("Playlist", "music.note.list") { actions.playlistSongs = SongSelectionRequest(songIDs: ids) }
                bar("Album", "square.stack") { actions.albumSongs = SongSelectionRequest(songIDs: ids) }
                bar("Favoris", "heart") { store.setFavorite(ids, true); store.lastError = "\(ids.count) titre(s) ajouté(s) aux favoris." }
                bar("Retirer", "trash") { actions.deleteMany = SongSelectionRequest(songIDs: ids) }
            }
            .disabled(ids.isEmpty)
            .opacity(ids.isEmpty ? 0.45 : 1)
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(theme.accent.opacity(0.3), lineWidth: 1))
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    private func bar(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        let theme = store.theme
        return Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.ui(size: 17, weight: .semibold))
                Text(title).font(.ui(size: 10, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .foregroundStyle(theme.accent)
            .background(theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
