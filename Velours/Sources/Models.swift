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
    var downloadInbox: Bool = false       // « Téléchargés récemment · à classer dans vos albums »
    var downloadedAt: Date? = nil
    var localEdit: Bool = false           // titre, artiste, album ou pochette modifiés sur l'iPhone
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

struct ArtistProfile: Codable, Hashable {
    var name: String = ""
    var image: String? = nil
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
    var vinylSeconds: Double = 1.8            // 33⅓ tours · 45 tours (1,33 s) · détendue (8 s)
    var coverAmbience: Bool = true
    var lightIntensity: Double = 0.65
    var lightTransition: Double = 2.2
    var typography: String = "studio"         // studio · editorial · soft
    var eclipseBackground: Bool = true
    var eclipsePulse: Bool = true
    var eclipseIntensity: Double = 0.78
    var eclipseSensitivity: Double = 1.05
    var eclipseDelayMs: Double = 0
    var startupAnimation: Bool = true
    var compact: Bool = false
    var rotation: Bool = true                 // l'écran pivote (mode paysage avec menu latéral)
    var coverSize: Double = 180
    var followPCStyle: Bool = true
    var shuffle: Bool = false
    var repeatMode: Int = 0       // 0 aucune · 1 toute la file · 2 un titre
    var equalizer: EqualizerSettings = EqualizerSettings()
    var lastAddress: String = ""
    var syncClips: Bool = true
    var sort: String = "title"
    var downloadVideos: Bool = false
    var videoQuality: Int = 1080
    var pcToken: String = ""                  // jeton remis par Velours PC (téléchargements à distance)
    var pcName: String = ""
}

/// Téléchargement demandé depuis l'iPhone et réalisé par Velours PC.
struct DownloadJob: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var kind: String = "link"                 // link · catalog · clip
    var label: String = ""
    var detail: String = ""
    var url: String = ""
    var country: String = "FR"
    var trackID: String = ""
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var trackNumber: Int = 0
    var discNumber: Int = 0
    var durationMs: Int64 = 0
    var identity: String = ""                 // titre existant (clip) : chemin du morceau sur le PC
    var songID: UUID? = nil                   // titre de l'iPhone qui recevra le clip
    var video: Bool = false
    var quality: Int = 1080
    var state: String = "waiting"             // waiting · sent · running · fetching · done · failed · cancelled
    var message: String = "En attente du PC"
    var percent: Double = -1
    var created: Date = Date()
    var resultSong: UUID? = nil

    var finished: Bool { state == "done" || state == "failed" || state == "cancelled" }
}

struct LibraryData: Codable {
    var songs: [Song] = []
    var mixes: [Mix] = []
    var userAlbums: [UserAlbum] = []
    var artistProfiles: [ArtistProfile] = []
    var hiddenAlbums: [String] = []
    var downloads: [DownloadJob] = []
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
        downloadInbox = c.value(.downloadInbox, base.downloadInbox)
        downloadedAt = c.value(.downloadedAt, base.downloadedAt)
        localEdit = c.value(.localEdit, base.localEdit)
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

extension ArtistProfile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.value(.name, "")
        image = c.value(.image, nil as String?)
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
        vinylSeconds = c.value(.vinylSeconds, base.vinylSeconds)
        coverAmbience = c.value(.coverAmbience, base.coverAmbience)
        lightIntensity = c.value(.lightIntensity, base.lightIntensity)
        lightTransition = c.value(.lightTransition, base.lightTransition)
        typography = c.value(.typography, base.typography)
        eclipseBackground = c.value(.eclipseBackground, base.eclipseBackground)
        eclipsePulse = c.value(.eclipsePulse, base.eclipsePulse)
        eclipseIntensity = c.value(.eclipseIntensity, base.eclipseIntensity)
        eclipseSensitivity = c.value(.eclipseSensitivity, base.eclipseSensitivity)
        eclipseDelayMs = c.value(.eclipseDelayMs, base.eclipseDelayMs)
        startupAnimation = c.value(.startupAnimation, base.startupAnimation)
        compact = c.value(.compact, base.compact)
        rotation = c.value(.rotation, base.rotation)
        coverSize = c.value(.coverSize, base.coverSize)
        followPCStyle = c.value(.followPCStyle, base.followPCStyle)
        shuffle = c.value(.shuffle, base.shuffle)
        repeatMode = c.value(.repeatMode, base.repeatMode)
        equalizer = c.value(.equalizer, base.equalizer)
        lastAddress = c.value(.lastAddress, base.lastAddress)
        syncClips = c.value(.syncClips, base.syncClips)
        sort = c.value(.sort, base.sort)
        downloadVideos = c.value(.downloadVideos, base.downloadVideos)
        videoQuality = c.value(.videoQuality, base.videoQuality)
        pcToken = c.value(.pcToken, base.pcToken)
        pcName = c.value(.pcName, base.pcName)
    }
}

extension DownloadJob {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let base = DownloadJob()
        id = c.value(.id, base.id)
        kind = c.value(.kind, base.kind)
        label = c.value(.label, base.label)
        detail = c.value(.detail, base.detail)
        url = c.value(.url, base.url)
        country = c.value(.country, base.country)
        trackID = c.value(.trackID, base.trackID)
        title = c.value(.title, base.title)
        artist = c.value(.artist, base.artist)
        album = c.value(.album, base.album)
        trackNumber = c.value(.trackNumber, base.trackNumber)
        discNumber = c.value(.discNumber, base.discNumber)
        durationMs = c.value(.durationMs, base.durationMs)
        identity = c.value(.identity, base.identity)
        songID = c.value(.songID, base.songID)
        video = c.value(.video, base.video)
        quality = c.value(.quality, base.quality)
        state = c.value(.state, base.state)
        message = c.value(.message, base.message)
        percent = c.value(.percent, base.percent)
        created = c.value(.created, base.created)
        resultSong = c.value(.resultSong, base.resultSong)
    }
}

extension LibraryData {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        songs = c.value(.songs, [Song]())
        mixes = c.value(.mixes, [Mix]())
        userAlbums = c.value(.userAlbums, [UserAlbum]())
        artistProfiles = c.value(.artistProfiles, [ArtistProfile]())
        hiddenAlbums = c.value(.hiddenAlbums, [String]())
        downloads = c.value(.downloads, [DownloadJob]())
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

/// Initiales d'un artiste (bulle sans photo, comme sur Velours PC).
func artistInitials(_ name: String) -> String {
    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let base = clean.isEmpty ? "Artiste inconnu" : clean
    let parts = base.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" }).map { String($0) }.filter { !$0.isEmpty }
    if parts.count > 1, let first = parts.first?.first, let last = parts.last?.first {
        return String([first, last]).uppercased()
    }
    return String(base.prefix(1)).uppercased()
}
