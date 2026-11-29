import Foundation
import SwiftUI
import UIKit

/// Bibliothèque Velours sur l'iPhone : musiques, playlists, albums, réglages.
/// Les fichiers sont rangés dans Documents/Velours (visible dans l'app Fichiers).
@MainActor
final class LibraryStore: ObservableObject {
    @Published var data = LibraryData() {
        didSet {
            if Typography.scheme != data.settings.typography { Typography.scheme = data.settings.typography }
        }
    }
    @Published var lastError: String? = nil
    /// Couleurs de la pochette en cours (Velours PC : « La couleur de votre musique »).
    @Published var ambient: AmbientPalette? = nil

    let root: URL
    let inbox: URL
    private var index: [UUID: Int] = [:]
    private var saveWork: DispatchWorkItem? = nil

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = documents.appendingPathComponent("Velours", isDirectory: true)
        inbox = documents.appendingPathComponent("À importer", isDirectory: true)
        for folder in ["Music", "Covers", "Clips"] {
            try? FileManager.default.createDirectory(at: root.appendingPathComponent(folder, isDirectory: true), withIntermediateDirectories: true)
        }
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        load()
        Typography.scheme = data.settings.typography
    }

    var libraryFile: URL { root.appendingPathComponent("library.json") }

    // MARK: Chargement / sauvegarde

    func load() {
        guard let raw = try? Data(contentsOf: libraryFile) else { rebuildIndex(); return }
        do {
            data = try JSONDecoder().decode(LibraryData.self, from: raw)
        } catch {
            // Fichier abîmé : on le garde de côté plutôt que de l'écraser.
            let backup = root.appendingPathComponent("library-illisible-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: libraryFile, to: backup)
            lastError = "La bibliothèque n'a pas pu être lue. Une copie a été gardée."
        }
        rebuildIndex()
    }

    func save() {
        rebuildIndex()
        saveWork?.cancel()
        let snapshot = data
        let target = libraryFile
        let work = DispatchWorkItem {
            do {
                let encoder = JSONEncoder()
                let raw = try encoder.encode(snapshot)
                try raw.write(to: target, options: .atomic)
            } catch {
                DispatchQueue.main.async { [weak self] in self?.lastError = "Sauvegarde impossible : \(error.localizedDescription)" }
            }
        }
        saveWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// Sauvegarde immédiate (fin de synchronisation, mise en arrière-plan).
    func saveNow() {
        rebuildIndex()
        saveWork?.cancel()
        do { try JSONEncoder().encode(data).write(to: libraryFile, options: .atomic) }
        catch { lastError = "Sauvegarde impossible : \(error.localizedDescription)" }
    }

    private func rebuildIndex() {
        var map: [UUID: Int] = [:]
        for (i, song) in data.songs.enumerated() { map[song.id] = i }
        index = map
    }

    // MARK: Fichiers

    func fileURL(_ relative: String?) -> URL? {
        guard let relative = relative, !relative.isEmpty else { return nil }
        return root.appendingPathComponent(relative)
    }

    func exists(_ relative: String?) -> Bool {
        guard let url = fileURL(relative) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    // MARK: Accès

    var songs: [Song] { data.songs }
    var settings: AppSettings { data.settings }
    var theme: VeloursTheme {
        VeloursTheme(accentKey: data.settings.accent, backgroundKey: data.settings.background,
                     ambient: data.settings.coverAmbience ? ambient : nil,
                     intensity: max(0, min(1, data.settings.lightIntensity)))
    }
    /// Thème sans les couleurs de la pochette (aperçus dans les réglages).
    var manualTheme: VeloursTheme { VeloursTheme(accentKey: data.settings.accent, backgroundKey: data.settings.background) }

    func song(_ id: UUID) -> Song? {
        guard let i = index[id], i < data.songs.count, data.songs[i].id == id else {
            return data.songs.first(where: { $0.id == id })
        }
        return data.songs[i]
    }

    func items(_ ids: [UUID]) -> [Song] { ids.compactMap { song($0) } }

    func hasClip(_ song: Song) -> Bool { exists(song.video) }

    var clipSongs: [Song] { data.songs.filter { hasClip($0) }.sorted { $0.added > $1.added } }

    var recentSongs: [Song] { Array(data.songs.sorted { $0.added > $1.added }.prefix(100)) }

    /// « Téléchargés récemment » : à classer dans vos albums, les plus récents en premier.
    var inboxSongs: [Song] {
        data.songs.filter { $0.downloadInbox }.sorted { ($0.downloadedAt ?? $0.added) > ($1.downloadedAt ?? $1.added) }
    }

    var favoriteSongs: [Song] { sorted(data.songs.filter { $0.favorite }) }

    func sorted(_ list: [Song], by key: String? = nil) -> [Song] {
        switch key ?? data.settings.sort {
        case "artist":
            return list.sorted { ($0.artist.velourKey, $0.album.velourKey, $0.discNumber, $0.trackNumber, $0.title.velourKey) < ($1.artist.velourKey, $1.album.velourKey, $1.discNumber, $1.trackNumber, $1.title.velourKey) }
        case "album":
            return list.sorted { ($0.album.velourKey, $0.discNumber, $0.trackNumber, $0.title.velourKey) < ($1.album.velourKey, $1.discNumber, $1.trackNumber, $1.title.velourKey) }
        case "recent":
            return list.sorted { $0.added > $1.added }
        default:
            return list.sorted { $0.title.velourKey < $1.title.velourKey }
        }
    }

    func search(_ text: String, in list: [Song]) -> [Song] {
        let query = text.velourKey
        guard !query.isEmpty else { return list }
        return list.filter { ($0.title + " " + $0.artist + " " + $0.album).velourKey.contains(query) }
    }

    var albums: [AlbumGroup] {
        var groups: [String: AlbumGroup] = [:]
        var order: [String] = []
        var artistsByAlbum: [String: [String: Int]] = [:]
        for song in data.songs {
            let key = song.album.velourKey
            if groups[key] == nil {
                groups[key] = AlbumGroup(id: key, title: song.album, artist: song.artist, cover: song.cover, songIDs: [])
                order.append(key)
            }
            groups[key]?.songIDs.append(song.id)
            if groups[key]?.cover == nil, song.cover != nil { groups[key]?.cover = song.cover }
            artistsByAlbum[key, default: [:]][song.artist, default: 0] += 1
        }
        for record in data.userAlbums {
            let key = record.title.velourKey
            if groups[key] == nil {
                groups[key] = AlbumGroup(id: key, title: record.title, artist: record.artist, cover: record.cover, songIDs: [])
                order.append(key)
            } else if let cover = record.cover, exists(cover) {
                groups[key]?.cover = cover
            }
        }
        var result: [AlbumGroup] = []
        let hidden = Set(data.hiddenAlbums.map { $0.velourKey })
        for key in order {
            guard var group = groups[key], !hidden.contains(key) else { continue }
            if let counts = artistsByAlbum[key] {
                if counts.count > 2 { group.artist = "Artistes variés" }
                else if let best = counts.max(by: { $0.value < $1.value }) { group.artist = best.key }
            }
            let tracks = items(group.songIDs).sorted { ($0.discNumber, $0.trackNumber, $0.title.velourKey) < ($1.discNumber, $1.trackNumber, $1.title.velourKey) }
            group.songIDs = tracks.map { $0.id }
            result.append(group)
        }
        return result.sorted { $0.title.velourKey < $1.title.velourKey }
    }

    var artists: [ArtistGroup] {
        var groups: [String: ArtistGroup] = [:]
        for song in data.songs {
            let key = song.artist.velourKey
            if var group = groups[key] {
                group.songCount += 1
                if group.cover == nil { group.cover = song.cover }
                groups[key] = group
            } else {
                groups[key] = ArtistGroup(id: key, name: song.artist, cover: song.cover, songCount: 1)
            }
        }
        return groups.values.sorted { $0.name.velourKey < $1.name.velourKey }
    }

    func artistSongs(_ name: String) -> [Song] {
        let key = name.velourKey
        return sorted(data.songs.filter { $0.artist.velourKey == key }, by: "album")
    }

    func mix(_ id: String) -> Mix? { data.mixes.first(where: { $0.id == id }) }

    func mixCover(_ mix: Mix) -> String? {
        if let cover = mix.cover, exists(cover) { return cover }
        return items(mix.songIDs).first(where: { $0.cover != nil })?.cover
    }

    // MARK: Modifications

    func update(_ id: UUID, _ change: (inout Song) -> Void) {
        guard let i = data.songs.firstIndex(where: { $0.id == id }) else { return }
        change(&data.songs[i])
        save()
    }

    func toggleFavorite(_ id: UUID) { update(id) { $0.favorite.toggle() } }

    func updateSettings(_ change: (inout AppSettings) -> Void) {
        change(&data.settings)
        save()
    }

    @discardableResult
    func createMix(_ name: String, songs ids: [UUID] = []) -> Mix {
        var mix = Mix()
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        mix.name = clean.isEmpty ? "Nouvelle playlist" : clean
        mix.songIDs = ids
        data.mixes.append(mix)
        save()
        return mix
    }

    func renameMix(_ id: String, to name: String) {
        guard let i = data.mixes.firstIndex(where: { $0.id == id }) else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty { data.mixes[i].name = clean; save() }
    }

    func deleteMix(_ id: String) {
        data.mixes.removeAll { $0.id == id }
        save()
    }

    func add(_ ids: [UUID], toMix id: String) {
        guard let i = data.mixes.firstIndex(where: { $0.id == id }) else { return }
        for songID in ids where !data.mixes[i].songIDs.contains(songID) { data.mixes[i].songIDs.append(songID) }
        save()
    }

    func removeFromMix(_ id: String, at offsets: IndexSet) {
        guard let i = data.mixes.firstIndex(where: { $0.id == id }) else { return }
        data.mixes[i].songIDs.remove(atOffsets: offsets)
        save()
    }

    func moveInMix(_ id: String, from source: IndexSet, to destination: Int) {
        guard let i = data.mixes.firstIndex(where: { $0.id == id }) else { return }
        data.mixes[i].songIDs.move(fromOffsets: source, toOffset: destination)
        save()
    }

    func addSongs(_ newSongs: [Song]) {
        data.songs.append(contentsOf: newSongs)
        save()
    }

    /// Retire des titres de l'iPhone (fichiers audio, clips et pochettes inutilisées compris).
    func deleteSongs(_ ids: Set<UUID>) {
        let removed = data.songs.filter { ids.contains($0.id) }
        data.songs.removeAll { ids.contains($0.id) }
        for i in data.mixes.indices { data.mixes[i].songIDs.removeAll { ids.contains($0) } }
        for song in removed {
            if let url = fileURL(song.file) { try? FileManager.default.removeItem(at: url) }
            if let url = fileURL(song.video) { try? FileManager.default.removeItem(at: url) }
        }
        save()
        collectGarbage()
    }

    func attachClip(_ songID: UUID, relative: String, size: Int64) {
        update(songID) { song in
            song.video = relative
            song.videoSize = size
        }
    }

    func removeAllClips() {
        for i in data.songs.indices {
            if let url = fileURL(data.songs[i].video) { try? FileManager.default.removeItem(at: url) }
            data.songs[i].video = nil
            data.songs[i].videoSize = 0
        }
        save()
    }

    func eraseEverything() {
        for folder in ["Music", "Covers", "Clips"] {
            let url = root.appendingPathComponent(folder, isDirectory: true)
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        let settings = data.settings
        data = LibraryData()
        data.settings = settings
        ambient = nil
        saveNow()
    }

    /// Supprime les fichiers qui ne sont plus utilisés par aucun titre, playlist ou album.
    func collectGarbage() {
        var used = Set<String>()
        for song in data.songs {
            used.insert(song.file)
            if let cover = song.cover { used.insert(cover) }
            if let video = song.video { used.insert(video) }
        }
        for mix in data.mixes { if let cover = mix.cover { used.insert(cover) } }
        for album in data.userAlbums { if let cover = album.cover { used.insert(cover) } }
        for profile in data.artistProfiles { if let image = profile.image { used.insert(image) } }
        for folder in ["Music", "Covers", "Clips"] {
            let directory = root.appendingPathComponent(folder, isDirectory: true)
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { continue }
            for name in names where !used.contains(folder + "/" + name) {
                try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
            }
        }
    }

    // MARK: Personnalisation (titres, albums, artistes, playlists)

    /// Enregistre une image choisie par l'utilisateur dans Covers/ (JPEG, 1400 px au plus).
    func saveCoverImage(_ image: UIImage) -> String? {
        let side = max(image.size.width, image.size.height)
        var picture = image
        if side > 1400 {
            let factor = 1400 / side
            let size = CGSize(width: image.size.width * factor, height: image.size.height * factor)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            picture = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        }
        guard let jpeg = picture.jpegData(compressionQuality: 0.9) else { return nil }
        let relative = "Covers/\(UUID().uuidString).jpg"
        guard let url = fileURL(relative) else { return nil }
        do { try jpeg.write(to: url, options: .atomic) } catch { lastError = "Image impossible à enregistrer."; return nil }
        return relative
    }

    func editSong(_ id: UUID, title: String, artist: String, album: String, cover: String?) {
        update(id) { song in
            let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanAlbum = album.trimmingCharacters(in: .whitespacesAndNewlines)
            song.title = cleanTitle.isEmpty ? song.title : cleanTitle
            song.artist = cleanArtist.isEmpty ? "Artiste inconnu" : cleanArtist
            song.album = cleanAlbum.isEmpty ? "Album inconnu" : cleanAlbum
            song.cover = cover
            song.localEdit = true
        }
        collectGarbage()
    }

    func setFavorite(_ ids: [UUID], _ value: Bool) {
        let set = Set(ids)
        for i in data.songs.indices where set.contains(data.songs[i].id) { data.songs[i].favorite = value }
        save()
    }

    /// Ajoute des titres à un album : ils prennent son nom, son artiste et sa pochette (comme Velours PC).
    @discardableResult
    func addToAlbum(_ album: AlbumGroup, songs ids: [UUID]) -> Int {
        let set = Set(ids)
        var count = 0
        for i in data.songs.indices where set.contains(data.songs[i].id) {
            if data.songs[i].album.velourKey == album.id {
                if data.songs[i].downloadInbox { data.songs[i].downloadInbox = false; count += 1 }
                continue
            }
            data.songs[i].album = album.title
            data.songs[i].artist = album.artist.isEmpty || album.artist == "Artistes variés" ? data.songs[i].artist : album.artist
            if let cover = album.cover, exists(cover) { data.songs[i].cover = cover }
            data.songs[i].downloadInbox = false
            data.songs[i].localEdit = true
            count += 1
        }
        save()
        return count
    }

    /// Crée un album personnel, même vide.
    func createAlbum(title: String, artist: String, cover: String?, songs ids: [UUID]) -> AlbumGroup? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = cleanTitle.velourKey
        if albums.contains(where: { $0.id == key }) {
            lastError = "Cet album existe déjà. Ouvrez-le pour ajouter des titres."
            return nil
        }
        data.hiddenAlbums.removeAll { $0.velourKey == key }
        data.userAlbums.append(UserAlbum(title: cleanTitle, artist: cleanArtist.isEmpty ? "Artiste inconnu" : cleanArtist, cover: cover))
        let group = AlbumGroup(id: key, title: cleanTitle, artist: cleanArtist.isEmpty ? "Artiste inconnu" : cleanArtist, cover: cover, songIDs: [])
        addToAlbum(group, songs: ids)
        return albums.first(where: { $0.id == key })
    }

    /// Renomme un album et change sa pochette pour tous ses titres.
    func editAlbum(_ album: AlbumGroup, title: String, artist: String, cover: String?) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let set = Set(album.songIDs)
        for i in data.songs.indices where set.contains(data.songs[i].id) {
            data.songs[i].album = cleanTitle
            if !cleanArtist.isEmpty && cleanArtist != "Artistes variés" { data.songs[i].artist = cleanArtist }
            if let cover = cover { data.songs[i].cover = cover }
            data.songs[i].localEdit = true
        }
        data.userAlbums.removeAll { $0.title.velourKey == album.id || $0.title.velourKey == cleanTitle.velourKey }
        data.userAlbums.append(UserAlbum(title: cleanTitle, artist: cleanArtist, cover: cover))
        save()
        collectGarbage()
    }

    /// « Supprimer l'album » : il disparaît des albums, ses titres restent dans la bibliothèque.
    func hideAlbum(_ album: AlbumGroup) {
        data.userAlbums.removeAll { $0.title.velourKey == album.id }
        if !data.hiddenAlbums.contains(where: { $0.velourKey == album.id }) { data.hiddenAlbums.append(album.title) }
        save()
    }

    func restoreAlbums() {
        data.hiddenAlbums.removeAll()
        save()
    }

    func updateMix(_ id: String?, name: String, details: String, cover: String?) -> String {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = id, let i = data.mixes.firstIndex(where: { $0.id == id }) {
            data.mixes[i].name = clean.isEmpty ? data.mixes[i].name : clean
            data.mixes[i].details = details.trimmingCharacters(in: .whitespacesAndNewlines)
            data.mixes[i].cover = cover
            save()
            collectGarbage()
            return id
        }
        var mix = Mix()
        mix.name = clean.isEmpty ? "Nouvelle playlist" : clean
        mix.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        mix.cover = cover
        data.mixes.append(mix)
        save()
        return mix.id
    }

    func artistImage(_ name: String) -> String? {
        let key = name.velourKey
        guard let profile = data.artistProfiles.first(where: { $0.name.velourKey == key }), let image = profile.image, exists(image) else { return nil }
        return image
    }

    func setArtistImage(_ name: String, _ image: String?) {
        let key = name.velourKey
        if let i = data.artistProfiles.firstIndex(where: { $0.name.velourKey == key }) {
            data.artistProfiles[i].image = image
        } else {
            data.artistProfiles.append(ArtistProfile(name: name, image: image))
        }
        save()
        collectGarbage()
    }

    // MARK: Statistiques

    func folderSize(_ folder: String) -> Int64 {
        let directory = root.appendingPathComponent(folder, isDirectory: true)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return 0 }
        var total: Int64 = 0
        for name in names {
            let path = directory.appendingPathComponent(name).path
            if let attributes = try? FileManager.default.attributesOfItem(atPath: path), let size = attributes[.size] as? NSNumber {
                total += size.int64Value
            }
        }
        return total
    }
}

func formatBytes(_ bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.allowedUnits = [.useMB, .useGB]
    return formatter.string(fromByteCount: bytes)
}
