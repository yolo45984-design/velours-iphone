import Foundation

// MARK: - Données de la bibliothèque (enregistrées dans Documents/Velours/library.json)

struct Song: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var file: String = ""                 // chemin relatif au dossier Velours (ex. Music/xxx.m4a)
    var title: String = "Sans titre"
    var artist: String = "Artiste inconnu"
    var album: String = "Album inconnu"
    var cover: String? = nil              // chemin relatif de la pochette
    var duration: Double = 0
    var trackNumber: Int = 0
    var discNumber: Int = 0
    var favorite: Bool = false
    var added: Date = Date()
    var transferIdentity: String? = nil   // chemin du morceau sur le PC (clé de synchronisation)
    var catalogIdentity: String? = nil
    var video: String? = nil              // chemin relatif du clip vidéo (MP4)
    var fileSize: Int64 = 0
    var videoSize: Int64 = 0
}

struct Mix: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String = "Nouvelle playlist"
    var details: String = ""
    var songIDs: [UUID] = []
    var cover: String? = nil
    var fromPC: Bool = false
}

struct UserAlbum: Codable, Hashable {
    var title: String = ""
    var artist: String = ""
    var cover: String? = nil
}

struct EqualizerSettings: Codable, Equatable {
    var enabled: Bool = false
    var bass: Double = 0          // 0…12 dB (renfort de basses)
    var preamp: Double = 0        // -12…6 dB
    var bands: [Double] = Array(repeating: 0, count: 10)   // 31 Hz … 16 kHz
}

struct AppSettings: Codable, Equatable {
    var accent: String = "lime"
    var background: String = "charcoal"
    var displayName: String = "Mon espace"
    var animateVinyl: Bool = true
    var coverAmbience: Bool = true
    var followPCStyle: Bool = true
    var shuffle: Bool = false
    var repeatMode: Int = 0       // 0 aucune · 1 toute la file · 2 un titre
    var equalizer: EqualizerSettings = EqualizerSettings()
    var lastAddress: String = ""
    var syncClips: Bool = true
    var sort: String = "title"
}

struct LibraryData: Codable {
    var songs: [Song] = []
    var mixes: [Mix] = []
    var userAlbums: [UserAlbum] = []
    var settings: AppSettings = AppSettings()
}

// Lecture tolérante : un champ absent (ancienne version) prend sa valeur par défaut.
extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        return (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

extension Song {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = Song()
        id = c.value(.id, base.id)
        file = c.value(.file, base.file)
        title = c.value(.title, base.title)
        artist = c.value(.artist, base.artist)
        album = c.value(.album, base.album)
        cover = c.value(.cover, base.cover)
        duration = c.value(.duration, base.duration)
        trackNumber = c.value(.trackNumber, base.trackNumber)
        discNumber = c.value(.discNumber, base.discNumber)
        favorite = c.value(.favorite, base.favorite)
        added = c.value(.added, base.added)
        transferIdentity = c.value(.transferIdentity, base.transferIdentity)
        catalogIdentity = c.value(.catalogIdentity, base.catalogIdentity)
        video = c.value(.video, base.video)
        fileSize = c.value(.fileSize, base.fileSize)
        videoSize = c.value(.videoSize, base.videoSize)
    }
}

extension Mix {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = Mix()
        id = c.value(.id, base.id)
        name = c.value(.name, base.name)
        details = c.value(.details, base.details)
        songIDs = c.value(.songIDs, base.songIDs)
        cover = c.value(.cover, base.cover)
        fromPC = c.value(.fromPC, base.fromPC)
    }
}

extension UserAlbum {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.value(.title, "")
        artist = c.value(.artist, "")
        cover = c.value(.cover, nil as String?)
    }
}

extension EqualizerSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = EqualizerSettings()
        enabled = c.value(.enabled, base.enabled)
        bass = c.value(.bass, base.bass)
        preamp = c.value(.preamp, base.preamp)
        let stored = c.value(.bands, base.bands)
        bands = (0..<10).map { $0 < stored.count ? stored[$0] : 0 }
    }
}

extension AppSettings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = AppSettings()
        accent = c.value(.accent, base.accent)
        background = c.value(.background, base.background)
        displayName = c.value(.displayName, base.displayName)
        animateVinyl = c.value(.animateVinyl, base.animateVinyl)
        coverAmbience = c.value(.coverAmbience, base.coverAmbience)
        followPCStyle = c.value(.followPCStyle, base.followPCStyle)
        shuffle = c.value(.shuffle, base.shuffle)
        repeatMode = c.value(.repeatMode, base.repeatMode)
        equalizer = c.value(.equalizer, base.equalizer)
        lastAddress = c.value(.lastAddress, base.lastAddress)
        syncClips = c.value(.syncClips, base.syncClips)
        sort = c.value(.sort, base.sort)
    }
}

extension LibraryData {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        songs = c.value(.songs, [Song]())
        mixes = c.value(.mixes, [Mix]())
        userAlbums = c.value(.userAlbums, [UserAlbum]())
        settings = c.value(.settings, AppSettings())
    }
}

// MARK: - Regroupements affichés

struct AlbumGroup: Identifiable, Hashable {
    var id: String          // clé normalisée
    var title: String
    var artist: String
    var cover: String?
    var songIDs: [UUID]
}

struct ArtistGroup: Identifiable, Hashable {
    var id: String
    var name: String
    var cover: String?
    var songCount: Int
}

extension String {
    /// Clé de comparaison : minuscules, sans accents ni espaces superflus.
    var velourKey: String {
        return folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

func formatTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds.rounded(.down))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
    return String(format: "%d:%02d", m, s)
}
