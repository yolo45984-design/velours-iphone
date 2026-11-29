import Foundation
import UIKit

// MARK: - Bibliothèque envoyée par Velours PC (Ma tablette › Transférer par Wi-Fi)

struct PCFile: Decodable, Sendable {
    var Index: Int?
    var Path: String?
    var Size: Int64?
}

struct PCSong: Decodable, Sendable {
    var Path: String?
    var TransferIdentity: String?
    var Title: String?
    var Artist: String?
    var Album: String?
    var Favorite: Bool?
    var Cover: String?
    var DurationSeconds: Double?
    var TrackNumber: Int?
    var DiscNumber: Int?
    var CatalogIdentity: String?
    var Added: String?
    var Video: String?
    var DownloadInbox: Bool?
    var DownloadedAt: String?
}

struct PCArtist: Decodable, Sendable {
    var Name: String?
    var Image: String?
}

struct PCMix: Decodable, Sendable {
    var Id: String?
    var Name: String?
    var Paths: [String]?
    var Description: String?
    var Cover: String?
}

struct PCAlbum: Decodable, Sendable {
    var Title: String?
    var Artist: String?
    var Cover: String?
}

struct PCEqualizer: Decodable, Sendable {
    var Enabled: Bool?
    var Bass: Double?
    var Preamp: Double?
    var Bands: [Double]?
}

struct PCManifest: Decodable, Sendable {
    var Songs: [PCSong]?
    var Mixes: [PCMix]?
    var UserAlbums: [PCAlbum]?
    var Accent: String?
    var Background: String?
    var DisplayName: String?
    var Equalizer: PCEqualizer?
    var TransferFiles: [PCFile]?
    var ArtistProfiles: [PCArtist]?
    var HiddenAlbums: [String]?
    var Typography: String?
    var CoverAmbience: Bool?
    var LightIntensity: Double?
    var LightTransitionSeconds: Double?
    var RetrowavePulse: Bool?
    var RetrowaveIntensity: Double?
    var RetrowaveSensitivity: Double?
    var RetrowaveDelayMs: Double?
    var EclipseBackground: Bool?
    var AnimateVinyl: Bool?
    var VinylSeconds: Double?
    var StartupAnimation: Bool?
    var Compact: Bool?
    var CoverSize: Double?
    var DownloadVideos: Bool?
    var VideoQuality: Int?
}

enum SyncError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }
}

struct SyncJob: Sendable {
    var file: PCFile
    var destination: String
}

struct SyncResult: Sendable {
    var job: SyncJob
    var ok: Bool
}

/// « Récupérer ma bibliothèque PC » : copie musiques, pochettes, playlists et clips vidéo par le Wi-Fi.
/// Une nouvelle récupération ne copie que ce qui a changé.
@MainActor
final class PCSync: ObservableObject {
    enum Phase { case idle, connecting, copying, done, failed }

    @Published var phase: Phase = .idle
    @Published var message = ""
    @Published var detail = ""
    @Published var progress: Double = 0

    private let store: LibraryStore
    private var task: Task<Void, Never>? = nil

    init(store: LibraryStore) { self.store = store }

    var isRunning: Bool { phase == .connecting || phase == .copying }

    func start(address: String, code: String, clips: Bool, player: PlayerModel, remote: RemoteDownloads? = nil) {
        guard !isRunning else { return }
        task = Task { await self.run(address: address, code: code, clips: clips, player: player, remote: remote) }
    }

    func cancel() { task?.cancel() }

    // MARK: Adresse

    /// Accepte « 192.168.1.20 », « 192.168.1.20:8765 » ou le lien complet affiché sur le PC.
    nonisolated static func endpoint(address: String, code: String) -> URL? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        var codeText = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        if lower.hasPrefix("http://") { text = String(text.dropFirst(7)) }
        else if lower.hasPrefix("https://") { text = String(text.dropFirst(8)) }
        let parts = text.split(separator: "/").map { String($0) }
        var host = (parts.first ?? "").replacingOccurrences(of: ",", with: ".")
        if codeText.isEmpty, parts.count >= 2 { codeText = parts[1] }
        if !host.contains(":") { host += ":8765" }
        let digits = codeText.filter { $0.isNumber }
        guard host.count > 6, digits.count >= 4 else { return nil }
        return URL(string: "http://\(host)/\(digits)/")
    }

    nonisolated static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 6 * 3600
        configuration.waitsForConnectivity = false
        configuration.httpMaximumConnectionsPerHost = 3
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return configuration
    }

    nonisolated static func explain(_ error: Error) -> String {
        if let sync = error as? SyncError, let text = sync.errorDescription { return text }
        if error is CancellationError { return "Copie interrompue. Relancez-la : seuls les fichiers manquants seront copiés." }
        if let url = error as? URLError {
            switch url.code {
            case .cancelled:
                return "Copie interrompue. Relancez-la : seuls les fichiers manquants seront copiés."
            case .timedOut, .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet, .dnsLookupFailed:
                return "Le PC ne répond pas. Vérifiez que l'iPhone et le PC sont sur le même Wi-Fi, que la fenêtre « Ma tablette » est ouverte sur le PC, et que Velours a accès au réseau local (Réglages › Confidentialité et sécurité › Réseau local)."
            default:
                return "Connexion impossible (\(url.code.rawValue)). Vérifiez l'adresse et le code."
            }
        }
        if error is DecodingError { return "La réponse du PC est illisible. Mettez Velours PC à jour (3.5 ou plus récent)." }
        return error.localizedDescription
    }

    nonisolated static func date(_ text: String?) -> Date? {
        guard let text = text, let range = text.range(of: "-?[0-9]+", options: .regularExpression), let ms = Double(text[range]) else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }

    private func fail(_ text: String) {
        phase = .failed
        message = text
    }

    // MARK: Récupération

    private func run(address: String, code: String, clips: Bool, player: PlayerModel, remote: RemoteDownloads?) async {
        guard let base = PCSync.endpoint(address: address, code: code) else {
            fail("Vérifiez l'adresse du PC (par ex. 192.168.1.20) et le code à 6 chiffres affichés sur le PC dans Velours › Ma tablette.")
            return
        }
        store.updateSettings { settings in
            settings.lastAddress = address
            settings.syncClips = clips
        }
        phase = .connecting
        progress = 0
        detail = ""
        message = "Connexion au PC…"
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }

        let session = URLSession(configuration: PCSync.configuration())
        defer { session.finishTasksAndInvalidate() }

        let manifest: PCManifest
        do {
            manifest = try await PCSync.fetchManifest(session: session, base: base, clips: clips)
        } catch {
            fail(PCSync.explain(error))
            return
        }
        // Velours PC 3.6 : l'iPhone est relié au PC pour les téléchargements (jeton durable).
        if let remote = remote, let host = base.host {
            await remote.pair(host: host + ":" + String(base.port ?? 8765), code: base.lastPathComponent)
        }

        // 1. Préparer : ce qui est déjà sur l'iPhone n'est pas recopié.
        var files: [String: PCFile] = [:]
        for file in manifest.TransferFiles ?? [] {
            if let path = file.Path, files[path] == nil { files[path] = file }
        }
        var existing: [String: Song] = [:]
        for song in store.data.songs {
            if let identity = song.transferIdentity, existing[identity] == nil { existing[identity] = song }
        }
        var jobs: [SyncJob] = []
        var coverTargets: [String: String] = [:]
        var incoming: [Song] = []
        var pathToID: [String: UUID] = [:]

        func cover(for remote: String?, keeping current: String?, reuse: Bool) -> String? {
            guard let remote = remote, !remote.isEmpty, let file = files[remote] else { return current }
            if let target = coverTargets[remote] { return target }
            if reuse, let current = current, store.exists(current) {
                coverTargets[remote] = current
                return current
            }
            let ext = (remote as NSString).pathExtension.lowercased()
            let target = "Covers/\(UUID().uuidString).\(ext.isEmpty ? "jpg" : ext)"
            jobs.append(SyncJob(file: file, destination: target))
            coverTargets[remote] = target
            return target
        }

        for remote in manifest.Songs ?? [] {
            guard let remotePath = remote.Path, !remotePath.isEmpty, let file = files[remotePath] else { continue }
            let identity = remote.TransferIdentity ?? remotePath
            let known = existing[identity]
            var song = known ?? Song()
            if known == nil { song.added = PCSync.date(remote.Added) ?? Date() }
            let keepLocal = known?.localEdit == true
            if !keepLocal {
                song.title = PCSync.text(remote.Title, "Sans titre")
                song.artist = PCSync.text(remote.Artist, "Artiste inconnu")
                song.album = PCSync.text(remote.Album, "Album inconnu")
                song.downloadInbox = remote.DownloadInbox ?? false
            }
            if let downloaded = PCSync.date(remote.DownloadedAt), downloaded.timeIntervalSince1970 > 86400 { song.downloadedAt = downloaded }
            song.favorite = remote.Favorite ?? song.favorite
            if let seconds = remote.DurationSeconds, seconds.isFinite, seconds > 0 { song.duration = seconds }
            song.trackNumber = remote.TrackNumber ?? 0
            song.discNumber = remote.DiscNumber ?? 0
            song.catalogIdentity = remote.CatalogIdentity
            song.transferIdentity = identity
            let size = file.Size ?? 0
            let upToDate = known != nil && store.exists(song.file) && song.fileSize == size && size > 0
            if !upToDate {
                let ext = (remotePath as NSString).pathExtension.lowercased()
                let target = "Music/\(song.id.uuidString).\(ext.isEmpty ? "m4a" : ext)"
                jobs.append(SyncJob(file: file, destination: target))
                song.file = target
                song.fileSize = size
            }
            if !keepLocal || song.cover == nil { song.cover = cover(for: remote.Cover, keeping: song.cover, reuse: known != nil) }
            if clips, let remoteVideo = remote.Video, !remoteVideo.isEmpty, let videoFile = files[remoteVideo] {
                let videoSize = videoFile.Size ?? 0
                let clipReady = store.exists(song.video) && song.videoSize == videoSize && videoSize > 0
                if !clipReady {
                    let target = "Clips/\(song.id.uuidString).mp4"
                    jobs.append(SyncJob(file: videoFile, destination: target))
                    song.video = target
                    song.videoSize = videoSize
                }
            }
            pathToID[remotePath] = song.id
            incoming.append(song)
        }

        var mixes = store.data.mixes
        var pcMixCount = 0
        for remote in manifest.Mixes ?? [] {
            let id = remote.Id ?? UUID().uuidString
            var mix = mixes.first(where: { $0.id == id }) ?? Mix(id: id)
            mix.name = PCSync.text(remote.Name, "Playlist")
            mix.details = remote.Description ?? ""
            mix.songIDs = (remote.Paths ?? []).compactMap { pathToID[$0] }
            mix.cover = cover(for: remote.Cover, keeping: mix.cover, reuse: true)
            mix.fromPC = true
            if let position = mixes.firstIndex(where: { $0.id == id }) { mixes[position] = mix } else { mixes.append(mix) }
            pcMixCount += 1
        }

        var albums = store.data.userAlbums
        for remote in manifest.UserAlbums ?? [] {
            let title = PCSync.text(remote.Title, "")
            guard !title.isEmpty else { continue }
            let key = title.velourKey
            var album = albums.first(where: { $0.title.velourKey == key }) ?? UserAlbum(title: title, artist: remote.Artist ?? "", cover: nil)
            album.artist = remote.Artist ?? album.artist
            album.cover = cover(for: remote.Cover, keeping: album.cover, reuse: true)
            if let position = albums.firstIndex(where: { $0.title.velourKey == key }) { albums[position] = album } else { albums.append(album) }
        }

        var profiles = store.data.artistProfiles
        for remote in manifest.ArtistProfiles ?? [] {
            let name = PCSync.text(remote.Name, "")
            guard !name.isEmpty, let image = remote.Image, !image.isEmpty else { continue }
            let key = name.velourKey
            let current = profiles.first(where: { $0.name.velourKey == key })
            let path = cover(for: image, keeping: current?.image, reuse: true)
            if let i = profiles.firstIndex(where: { $0.name.velourKey == key }) { profiles[i].image = path } else { profiles.append(ArtistProfile(name: name, image: path)) }
        }

        // 2. Copier (3 fichiers à la fois).
        phase = .copying
        let total = jobs.reduce(Int64(0)) { $0 + max(0, $1.file.Size ?? 0) }
        var copiedBytes: Int64 = 0
        var copied = 0
        var failedTargets = Set<String>()
        message = jobs.isEmpty ? "Tout est déjà sur votre iPhone. Mise à jour des informations…" : "Copie de \(jobs.count) fichier(s) depuis le PC…"
        detail = jobs.isEmpty ? "" : "0 / \(jobs.count) · 0 Mo / \(formatBytes(total))"
        let root = store.root
        var pending = jobs[...]
        await withTaskGroup(of: SyncResult.self) { group in
            for _ in 0..<min(3, pending.count) {
                let job = pending.removeFirst()
                group.addTask { await PCSync.download(job, base: base, session: session, root: root) }
            }
            while let result = await group.next() {
                copied += 1
                copiedBytes += max(0, result.job.file.Size ?? 0)
                if !result.ok { failedTargets.insert(result.job.destination) }
                progress = total > 0 ? Double(copiedBytes) / Double(total) : Double(copied) / Double(max(1, jobs.count))
                detail = "\(copied) / \(jobs.count) · \(formatBytes(copiedBytes)) / \(formatBytes(total))"
                if !Task.isCancelled, !pending.isEmpty {
                    let job = pending.removeFirst()
                    group.addTask { await PCSync.download(job, base: base, session: session, root: root) }
                }
            }
        }
        let interrupted = Task.isCancelled

        // 3. Fusionner dans la bibliothèque de l'iPhone.
        var library = store.data
        var position: [UUID: Int] = [:]
        for (i, song) in library.songs.enumerated() { position[song.id] = i }
        var added = 0, updated = 0, clipCount = 0
        for var song in incoming {
            guard store.exists(song.file) else { continue }
            if let cover = song.cover, !store.exists(cover) { song.cover = nil }
            if let video = song.video, !store.exists(video) { song.video = nil; song.videoSize = 0 }
            if song.video != nil { clipCount += 1 }
            if let i = position[song.id] { library.songs[i] = song; updated += 1 }
            else { library.songs.append(song); added += 1 }
        }
        let allIDs = Set(library.songs.map { $0.id })
        for i in mixes.indices {
            mixes[i].songIDs = mixes[i].songIDs.filter { allIDs.contains($0) }
            if let cover = mixes[i].cover, !store.exists(cover) { mixes[i].cover = nil }
        }
        for i in albums.indices {
            if let cover = albums[i].cover, !store.exists(cover) { albums[i].cover = nil }
        }
        for i in profiles.indices {
            if let image = profiles[i].image, !store.exists(image) { profiles[i].image = nil }
        }
        library.mixes = mixes
        library.userAlbums = albums
        library.artistProfiles = profiles
        for hidden in manifest.HiddenAlbums ?? [] where !library.hiddenAlbums.contains(where: { $0.velourKey == hidden.velourKey }) {
            library.hiddenAlbums.append(hidden)
        }
        if library.settings.followPCStyle {
            var s = library.settings
            if let value = manifest.Typography, ["studio", "editorial", "soft"].contains(value) { s.typography = value }
            if let value = manifest.CoverAmbience { s.coverAmbience = value }
            if let value = manifest.LightIntensity, value.isFinite { s.lightIntensity = max(0, min(1, value)) }
            if let value = manifest.LightTransitionSeconds, value.isFinite { s.lightTransition = max(0.5, min(6, value)) }
            if let value = manifest.RetrowavePulse { s.eclipsePulse = value }
            if let value = manifest.RetrowaveIntensity, value.isFinite { s.eclipseIntensity = max(0, min(1, value)) }
            if let value = manifest.RetrowaveSensitivity, value.isFinite { s.eclipseSensitivity = max(0.5, min(2.5, value)) }
            if let value = manifest.RetrowaveDelayMs, value.isFinite { s.eclipseDelayMs = max(-250, min(250, value)) }
            if let value = manifest.EclipseBackground { s.eclipseBackground = value }
            if let value = manifest.AnimateVinyl { s.animateVinyl = value }
            if let value = manifest.VinylSeconds, value.isFinite { s.vinylSeconds = max(1, min(30, value)) }
            if let value = manifest.StartupAnimation { s.startupAnimation = value }
            if let value = manifest.Compact { s.compact = value }
            if let value = manifest.CoverSize, value.isFinite { s.coverSize = value }
            if let value = manifest.DownloadVideos { s.downloadVideos = value }
            if let value = manifest.VideoQuality { s.videoQuality = value >= 1080 ? 1080 : (value >= 720 ? 720 : 480) }
            library.settings = s
        }
        if library.settings.followPCStyle {
            if let accent = manifest.Accent, VeloursTheme.accents.contains(where: { $0.key == accent }) { library.settings.accent = accent }
            if let background = manifest.Background, VeloursTheme.backgrounds.contains(where: { $0.key == background }) { library.settings.background = background }
            if let name = manifest.DisplayName, !name.isEmpty { library.settings.displayName = name }
            if let eq = manifest.Equalizer {
                var settings = EqualizerSettings()
                settings.enabled = eq.Enabled ?? false
                settings.bass = eq.Bass ?? 0
                settings.preamp = eq.Preamp ?? 0
                let bands = eq.Bands ?? []
                settings.bands = (0..<10).map { $0 < bands.count ? bands[$0] : 0 }
                library.settings.equalizer = settings
            }
        }
        store.data = library
        store.saveNow()
        store.collectGarbage()
        player.applyEqualizer()

        let failures = failedTargets.count
        var summary = "\(added) nouveau(x) titre(s), \(updated) mis à jour, \(pcMixCount) playlist(s)"
        if clips { summary += ", \(clipCount) clip(s) vidéo" }
        if interrupted {
            phase = .failed
            message = "Copie interrompue. " + summary + ". Relancez pour terminer : seuls les fichiers manquants seront copiés."
        } else if failures > 0 {
            phase = .failed
            message = summary + ". \(failures) fichier(s) n'ont pas pu être copiés : relancez la récupération pour les reprendre."
        } else {
            phase = .done
            message = "Bibliothèque à jour : " + summary + "."
            progress = 1
        }
    }

    nonisolated static func text(_ value: String?, _ fallback: String) -> String {
        let clean = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? fallback : clean
    }

    nonisolated static func fetchManifest(session: URLSession, base: URL, clips: Bool) async throws -> PCManifest {
        var names = ["library.json"]
        if clips { names.insert("library-clips.json", at: 0) }
        var lastError: Error = SyncError.message("Le PC n'a pas répondu.")
        for name in names {
            let (data, response) = try await session.data(from: base.appendingPathComponent(name))
            guard let http = response as? HTTPURLResponse else { continue }
            if http.statusCode == 200 { return try JSONDecoder().decode(PCManifest.self, from: data) }
            if http.statusCode == 404 && name == "library-clips.json" { continue }
            if http.statusCode == 403 {
                throw SyncError.message("Le PC refuse la connexion : le code a expiré (2 heures) ou le réseau n'est pas un réseau privé. Relancez « Ma tablette » sur le PC.")
            }
            if http.statusCode == 429 {
                throw SyncError.message("Trop d'essais avec un mauvais code. Attendez une minute, vérifiez le code puis réessayez.")
            }
            lastError = SyncError.message("Le PC a refusé la demande (erreur \(http.statusCode)). Vérifiez le code à 6 chiffres.")
        }
        throw lastError
    }

    nonisolated static func download(_ job: SyncJob, base: URL, session: URLSession, root: URL) async -> SyncResult {
        guard let index = job.file.Index else { return SyncResult(job: job, ok: false) }
        let source = base.appendingPathComponent("file").appendingPathComponent(String(index))
        let destination = root.appendingPathComponent(job.destination)
        for _ in 0..<2 {
            if Task.isCancelled { break }
            do {
                let (temporary, response) = try await session.download(from: source)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    try? FileManager.default.removeItem(at: temporary)
                    continue
                }
                try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                try FileManager.default.moveItem(at: temporary, to: destination)
                return SyncResult(job: job, ok: true)
            } catch {
                continue
            }
        }
        return SyncResult(job: job, ok: false)
    }
}
