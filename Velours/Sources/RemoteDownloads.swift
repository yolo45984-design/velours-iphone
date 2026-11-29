import Foundation
import UIKit

// MARK: - Réponses de Velours PC (3.6 et plus) : /remote/…

struct RemoteFile: Decodable, Sendable {
    var Id: String?
    var Size: Int64?
    var Ext: String?
}

struct RemoteSong: Decodable, Sendable {
    var Title: String?
    var Artist: String?
    var Album: String?
    var Duration: Double?
    var TrackNumber: Int?
    var DiscNumber: Int?
    var CatalogIdentity: String?
    var Identity: String?
    var Audio: RemoteFile?
    var Cover: RemoteFile?
    var Video: RemoteFile?
}

struct RemoteJobState: Decodable, Sendable {
    var Id: String?
    var State: String?
    var Message: String?
    var Percent: Double?
    var Song: RemoteSong?
}

struct RemoteJobList: Decodable, Sendable {
    var Jobs: [RemoteJobState]?
}

struct RemoteStatus: Decodable, Sendable {
    var Name: String?
    var Version: String?
}

struct RemotePairing: Decodable, Sendable {
    var Token: String?
    var Name: String?
    var Version: String?
}

/// Téléchargements demandés depuis l'iPhone : Velours PC les fait (yt-dlp, FFmpeg),
/// puis l'iPhone reçoit la musique, sa pochette et son clip. Sans PC joignable, la demande attend.
@MainActor
final class RemoteDownloads: ObservableObject {
    enum Link: Equatable { case unpaired, searching, online, offline, outdated }

    @Published private(set) var link: Link
    @Published private(set) var pcName: String
    @Published var message: String? = nil

    private let store: LibraryStore
    private var loop: Task<Void, Never>? = nil
    private var lastScan = Date.distantPast
    private let session: URLSession
    private let quick: URLSession

    init(store: LibraryStore) {
        self.store = store
        link = store.settings.pcToken.isEmpty ? .unpaired : .offline
        pcName = store.settings.pcName
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 6 * 3600
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
        let fast = URLSessionConfiguration.ephemeral
        fast.timeoutIntervalForRequest = 3
        fast.timeoutIntervalForResource = 6
        fast.waitsForConnectivity = false
        fast.httpMaximumConnectionsPerHost = 2
        quick = URLSession(configuration: fast)
    }

    var paired: Bool { !store.settings.pcToken.isEmpty }
    var jobs: [DownloadJob] { store.data.downloads.sorted { $0.created > $1.created } }
    var activeCount: Int { store.data.downloads.filter { !$0.finished }.count }

    var statusText: String {
        switch link {
        case .unpaired: return "Pas encore relié au PC. Faites une fois Réglages › Récupérer ma bibliothèque PC (Velours PC 3.6 ou plus récent) : l’iPhone sera relié automatiquement."
        case .outdated: return "Velours PC doit être mis à jour (3.6 ou plus récent) pour télécharger depuis l’iPhone."
        case .searching: return "Recherche de Velours PC sur le Wi-Fi…"
        case .online: return "Velours PC est prêt" + (pcName.isEmpty ? "" : " · " + pcName) + ". Les téléchargements se font sur le PC, puis arrivent ici."
        case .offline: return "Velours PC n’est pas joignable. Vos demandes attendent : elles partiront dès que l’iPhone et le PC (Velours ouvert) seront sur le même Wi-Fi."
        }
    }

    // MARK: Liaison avec le PC

    /// Hôte du PC (ex. 192.168.1.20:8765) d'après l'adresse mémorisée.
    nonisolated static func host(from address: String) -> String? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        if lower.hasPrefix("http://") { text = String(text.dropFirst(7)) } else if lower.hasPrefix("https://") { text = String(text.dropFirst(8)) }
        var host = String(text.split(separator: "/").first ?? "").replacingOccurrences(of: ",", with: ".")
        guard host.count >= 7 else { return nil }
        if !host.contains(":") { host += ":8765" }
        return host
    }

    nonisolated static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    private func base(_ host: String) -> URL? {
        let token = store.settings.pcToken
        guard !token.isEmpty else { return nil }
        return URL(string: "http://\(host)/remote/\(token)/")
    }

    /// Appelé après une récupération réussie : le PC remet un jeton durable à l'iPhone.
    func pair(host: String, code: String) async {
        let digits = code.filter { $0.isNumber }
        let name = RemoteDownloads.encode(UIDevice.current.name)
        guard let url = URL(string: "http://\(host)/remote/pair?code=\(digits)&name=\(name)") else { return }
        do {
            let (data, response) = try await quick.data(from: url)
            guard let http = response as? HTTPURLResponse else { return }
            if http.statusCode == 404 { if !paired { link = .outdated }; return }
            guard http.statusCode == 200, let pairing = try? JSONDecoder().decode(RemotePairing.self, from: data),
                  let token = pairing.Token, !token.isEmpty else { return }
            store.updateSettings { settings in
                settings.pcToken = token
                settings.pcName = pairing.Name ?? ""
            }
            pcName = pairing.Name ?? ""
            link = .online
            wake()
        } catch { }
    }

    func forgetPC() {
        store.updateSettings { settings in settings.pcToken = ""; settings.pcName = "" }
        pcName = ""
        link = .unpaired
    }

    /// Vérifie que le PC répond avec ce jeton ; sinon cherche le PC sur le Wi-Fi.
    func reachablePC() async -> String? {
        guard paired else { link = .unpaired; return nil }
        if let host = RemoteDownloads.host(from: store.settings.lastAddress), await check(host) { return host }
        guard Date().timeIntervalSince(lastScan) > 90 else { return nil }
        lastScan = Date()
        let before = link
        link = .searching
        if let found = await scan() {
            if await check(found) {
                store.updateSettings { $0.lastAddress = found }
                return found
            }
        }
        if link == .searching { link = before == .searching ? .offline : (before == .online ? .offline : before) }
        return nil
    }

    private func check(_ host: String) async -> Bool {
        guard let url = base(host)?.appendingPathComponent("status") else { return false }
        do {
            let (data, response) = try await quick.data(from: url)
            guard let http = response as? HTTPURLResponse else { return false }
            if http.statusCode == 401 || http.statusCode == 403 {
                // Le PC ne reconnaît plus l'iPhone (iPhones oubliés sur le PC).
                forgetPC()
                return false
            }
            if http.statusCode == 404 { link = .outdated; return false }
            guard http.statusCode == 200 else { return false }
            if let status = try? JSONDecoder().decode(RemoteStatus.self, from: data), let name = status.Name, !name.isEmpty, name != pcName {
                pcName = name
                store.updateSettings { $0.pcName = name }
            }
            link = .online
            return true
        } catch {
            return false
        }
    }

    /// Adresse Wi-Fi de l'iPhone (ex. 192.168.1.34).
    nonisolated static func wifiAddress() -> String? {
        var pointer: UnsafeMutablePointer<ifaddrs>? = nil
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }
        var found: String? = nil
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: item.pointee.ifa_name)
            guard name.hasPrefix("en") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                let text = String(cString: host)
                if name == "en0" { return text }
                if found == nil { found = text }
            }
        }
        return found
    }

    /// Cherche Velours PC sur le même réseau (adresses voisines de l'iPhone).
    private func scan() async -> String? {
        guard let own = RemoteDownloads.wifiAddress() else { return nil }
        let parts = own.split(separator: ".")
        guard parts.count == 4 else { return nil }
        let prefix = parts[0...2].joined(separator: ".")
        let session = quick
        let candidates = (1...254).map { "\(prefix).\($0):8765" }.filter { !$0.hasPrefix(own + ":") }
        let probe: @Sendable (String) async -> String? = { candidate in
            guard let url = URL(string: "http://\(candidate)/remote/ping") else { return nil }
            var request = URLRequest(url: url)
            request.timeoutInterval = 1.2
            guard let (data, response) = try? await session.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  String(decoding: data, as: UTF8.self).contains("Velours") else { return nil }
            return candidate
        }
        return await withTaskGroup(of: String?.self) { group -> String? in
            var index = 0
            while index < candidates.count && index < 48 {
                let candidate = candidates[index]
                group.addTask { await probe(candidate) }
                index += 1
            }
            while let result = await group.next() {
                if let found = result { group.cancelAll(); return found }
                if index < candidates.count {
                    let candidate = candidates[index]
                    group.addTask { await probe(candidate) }
                    index += 1
                }
            }
            return nil
        }
    }

    // MARK: Demandes

    func addLinks(_ links: [String], video: Bool, quality: Int) {
        for link in links {
            var job = DownloadJob()
            job.kind = "link"
            job.url = link
            job.label = link
            job.detail = "Lien YouTube"
            job.video = video
            job.quality = quality
            store.data.downloads.append(job)
        }
        store.save()
        message = "\(links.count) lien(s) ajouté(s) à vos téléchargements."
        wake()
    }

    func addCatalog(_ items: [CatalogItem], video: Bool, quality: Int) {
        for item in items {
            var job = DownloadJob()
            job.kind = "catalog"
            job.country = item.country
            job.trackID = item.id
            job.title = item.title
            job.artist = item.artist
            job.album = item.album
            job.trackNumber = item.trackNumber
            job.discNumber = item.discNumber
            job.durationMs = item.durationMs
            job.label = item.title + " · " + item.artist
            job.detail = item.album
            job.video = video
            job.quality = quality
            store.data.downloads.append(job)
        }
        store.save()
        message = "\(items.count) titre(s) ajouté(s) à vos téléchargements."
        wake()
    }

    func requestClip(for song: Song) {
        if store.data.downloads.contains(where: { $0.kind == "clip" && $0.songID == song.id && !$0.finished }) {
            message = "Le clip de « \(song.title) » est déjà demandé."
            return
        }
        var job = DownloadJob()
        job.kind = "clip"
        job.songID = song.id
        job.identity = song.transferIdentity ?? ""
        job.title = song.title
        job.artist = song.artist
        job.album = song.album
        job.durationMs = Int64(max(0, song.duration) * 1000)
        job.label = "Clip · " + song.title
        job.detail = song.artist
        job.video = true
        job.quality = store.settings.videoQuality
        store.data.downloads.append(job)
        store.save()
        message = paired ? "Clip de « \(song.title) » demandé à Velours PC." : "Clip demandé : il sera téléchargé dès que l’iPhone sera relié à Velours PC."
        wake()
    }

    private func update(_ id: String, _ change: (inout DownloadJob) -> Void) {
        guard let i = store.data.downloads.firstIndex(where: { $0.id == id }) else { return }
        change(&store.data.downloads[i])
        store.save()
    }

    func retryFailed() {
        for i in store.data.downloads.indices where store.data.downloads[i].state == "failed" || store.data.downloads[i].state == "cancelled" {
            store.data.downloads[i].state = "waiting"
            store.data.downloads[i].message = "En attente du PC"
            store.data.downloads[i].percent = -1
        }
        store.save()
        wake()
    }

    func cancel(_ job: DownloadJob) {
        let wasSent = job.state == "sent" || job.state == "running"
        update(job.id) { $0.state = "cancelled"; $0.message = "Annulé" }
        guard wasSent, let host = RemoteDownloads.host(from: store.settings.lastAddress), let url = base(host)?.appendingPathComponent("cancel") else { return }
        let target = URL(string: url.absoluteString + "?id=" + RemoteDownloads.encode(job.id))
        let session = quick
        Task.detached { if let target = target { _ = try? await session.data(from: target) } }
    }

    func remove(_ job: DownloadJob) {
        if !job.finished { cancel(job) }
        store.data.downloads.removeAll { $0.id == job.id }
        store.save()
    }

    func clearFinished() {
        store.data.downloads.removeAll { $0.finished }
        store.save()
    }

    // MARK: Boucle : envoyer, suivre, récupérer

    func wake() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            await self?.run()
        }
    }

    private func run() async {
        defer { loop = nil }
        while !Task.isCancelled {
            guard store.data.downloads.contains(where: { !$0.finished }) else {
                if paired && link != .online { _ = await reachablePC() }
                return
            }
            guard paired else { link = .unpaired; return }
            guard let host = await reachablePC(), let base = base(host) else {
                if link != .outdated && link != .unpaired { link = .offline }
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                continue
            }
            await submit(base)
            await poll(base)
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    private func query(_ job: DownloadJob) -> String {
        var items: [(String, String)] = [("id", job.id), ("kind", job.kind), ("video", job.video ? "1" : "0"), ("quality", String(job.quality))]
        switch job.kind {
        case "link":
            items.append(("url", job.url))
        case "catalog":
            items += [("country", job.country), ("track", job.trackID), ("title", job.title), ("artist", job.artist), ("album", job.album),
                      ("number", String(job.trackNumber)), ("disc", String(job.discNumber)), ("ms", String(job.durationMs))]
        default:
            items += [("identity", job.identity), ("title", job.title), ("artist", job.artist), ("album", job.album), ("ms", String(job.durationMs))]
        }
        return items.map { $0.0 + "=" + RemoteDownloads.encode($0.1) }.joined(separator: "&")
    }

    private func submit(_ base: URL) async {
        let waiting = store.data.downloads.filter { $0.state == "waiting" }
        for job in waiting {
            guard let url = URL(string: base.absoluteString + "add?" + query(job)) else { continue }
            do {
                let (data, response) = try await quick.data(from: url)
                guard let http = response as? HTTPURLResponse else { continue }
                if http.statusCode == 200 {
                    update(job.id) { $0.state = "sent"; $0.message = "Envoyé à Velours PC" }
                } else if http.statusCode == 400 {
                    let text = String(decoding: data, as: UTF8.self)
                    update(job.id) { $0.state = "failed"; $0.message = text.isEmpty ? "Demande refusée par le PC." : text }
                }
            } catch {
                return
            }
        }
    }

    private func poll(_ base: URL) async {
        let tracked = store.data.downloads.filter { $0.state == "sent" || $0.state == "running" || $0.state == "fetching" }
        guard !tracked.isEmpty else { return }
        guard let (data, response) = try? await quick.data(from: base.appendingPathComponent("jobs")),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let list = try? JSONDecoder().decode(RemoteJobList.self, from: data) else { return }
        var remote: [String: RemoteJobState] = [:]
        for item in list.Jobs ?? [] { if let id = item.Id { remote[id] = item } }
        for job in tracked {
            guard let state = remote[job.id] else {
                // Le PC a redémarré : on renvoie la demande.
                if job.state != "fetching" { update(job.id) { $0.state = "waiting"; $0.message = "Renvoi au PC…" } }
                continue
            }
            switch state.State ?? "" {
            case "done":
                if job.state != "fetching" {
                    update(job.id) { $0.state = "fetching"; $0.message = "Arrivée sur l’iPhone…"; $0.percent = -1 }
                    await receive(job, state.Song, base: base)
                }
            case "failed", "cancelled":
                let text = state.Message ?? "Échec"
                update(job.id) { $0.state = state.State ?? "failed"; $0.message = text; $0.percent = -1 }
                forget(job.id, base: base)
            default:
                let text = state.Message ?? "Téléchargement sur le PC…"
                let percent = state.Percent ?? -1
                if job.message != text || job.percent != percent || job.state != "running" {
                    update(job.id) { $0.state = "running"; $0.message = text; $0.percent = percent }
                }
            }
        }
    }

    private func forget(_ id: String, base: URL) {
        let url = URL(string: base.absoluteString + "forget?id=" + RemoteDownloads.encode(id))
        let session = quick
        Task.detached { if let url = url { _ = try? await session.data(from: url) } }
    }

    private func fetch(_ file: RemoteFile?, base: URL, folder: String, name: String) async -> (String, Int64)? {
        guard let file = file, let id = file.Id, !id.isEmpty else { return nil }
        var ext = (file.Ext ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if ext.isEmpty || ext.count > 5 { ext = folder == "Clips" ? "mp4" : (folder == "Covers" ? "jpg" : "m4a") }
        let relative = "\(folder)/\(name).\(ext)"
        guard let destination = store.fileURL(relative) else { return nil }
        for _ in 0..<2 {
            do {
                let (temporary, response) = try await session.download(from: base.appendingPathComponent("file").appendingPathComponent(id))
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { try? FileManager.default.removeItem(at: temporary); continue }
                try? FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
                try FileManager.default.moveItem(at: temporary, to: destination)
                let size = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? NSNumber)?.int64Value ?? (file.Size ?? 0)
                return (relative, size)
            } catch {
                continue
            }
        }
        return nil
    }

    private func receive(_ job: DownloadJob, _ result: RemoteSong?, base: URL) async {
        guard let result = result else {
            update(job.id) { $0.state = "failed"; $0.message = "Le PC n’a rien renvoyé." }
            return
        }
        if job.kind == "clip" {
            guard let songID = job.songID, store.song(songID) != nil else {
                update(job.id) { $0.state = "failed"; $0.message = "Le titre n’est plus sur l’iPhone." }
                forget(job.id, base: base)
                return
            }
            guard let video = await fetch(result.Video, base: base, folder: "Clips", name: songID.uuidString) else {
                update(job.id) { $0.state = "failed"; $0.message = result.Video == nil ? "Pas de clip officiel trouvé." : "Copie du clip interrompue. Réessayez." }
                if result.Video == nil { forget(job.id, base: base) }
                return
            }
            store.attachClip(songID, relative: video.0, size: video.1)
            update(job.id) { $0.state = "done"; $0.message = "Clip vidéo prêt"; $0.resultSong = songID; $0.percent = 100 }
            message = "Le clip de « \(job.title) » est arrivé sur l’iPhone."
            forget(job.id, base: base)
            return
        }

        let identity = result.Identity ?? ""
        var song = store.data.songs.first(where: { !identity.isEmpty && $0.transferIdentity == identity }) ?? Song()
        let known = store.song(song.id) != nil
        let audioSize = result.Audio?.Size ?? 0
        if !(known && store.exists(song.file) && song.fileSize == audioSize && audioSize > 0) {
            guard let audio = await fetch(result.Audio, base: base, folder: "Music", name: song.id.uuidString) else {
                update(job.id) { $0.state = "sent"; $0.message = "Copie interrompue, nouvel essai…" }
                return
            }
            song.file = audio.0
            song.fileSize = audio.1
        }
        if !song.localEdit {
            song.title = PCSync.text(result.Title, job.title.isEmpty ? "Audio YouTube" : job.title)
            song.artist = PCSync.text(result.Artist, "Artiste inconnu")
            song.album = PCSync.text(result.Album, "YouTube")
            if let cover = await fetch(result.Cover, base: base, folder: "Covers", name: UUID().uuidString) { song.cover = cover.0 }
        }
        if let duration = result.Duration, duration > 0 { song.duration = duration }
        song.trackNumber = result.TrackNumber ?? song.trackNumber
        song.discNumber = result.DiscNumber ?? song.discNumber
        song.catalogIdentity = result.CatalogIdentity ?? song.catalogIdentity
        if !identity.isEmpty { song.transferIdentity = identity }
        if result.Video != nil, let video = await fetch(result.Video, base: base, folder: "Clips", name: song.id.uuidString) {
            song.video = video.0
            song.videoSize = video.1
        }
        if !known {
            song.added = Date()
            song.downloadInbox = true
            song.downloadedAt = Date()
        }
        if let i = store.data.songs.firstIndex(where: { $0.id == song.id }) { store.data.songs[i] = song } else { store.data.songs.append(song) }
        let note = job.video ? (song.video != nil ? " · clip vidéo prêt" : " · pas de clip officiel trouvé") : ""
        update(job.id) { $0.state = "done"; $0.message = (known ? "Déjà présent · " : "Arrivé sur l’iPhone · ") + song.title + note; $0.resultSong = song.id; $0.percent = 100 }
        store.saveNow()
        message = "« \(song.title) » est arrivé sur l’iPhone."
        forget(job.id, base: base)
    }
}

// MARK: - Catalogue (même recherche que « Trouver une musique » sur Velours PC)

struct CatalogItem: Identifiable, Hashable, Sendable {
    var kind: String            // song · album · artist
    var id: String
    var title: String
    var artist: String = ""
    var album: String = ""
    var genre: String = ""
    var country: String = "FR"
    var releaseDate: String = ""
    var durationMs: Int64 = 0
    var trackNumber: Int = 0
    var discNumber: Int = 0
    var count: Int = 0
    var artwork: String? = nil

    var line: String {
        switch kind {
        case "song": return artist + (album.isEmpty ? "" : " · " + album)
        case "album": return artist + (count > 0 ? " · \(count) titres" : "") + (releaseDate.count >= 4 ? " · " + String(releaseDate.prefix(4)) : "")
        default: return genre
        }
    }
}

struct CatalogPage: Sendable {
    var heading: String
    var kind: String
    var country: String
    var expected: Int = 0
    var items: [CatalogItem] = []
}

private struct CatalogRaw: Decodable { var results: [CatalogEntry]? }
private struct CatalogEntry: Decodable {
    var wrapperType: String?
    var kind: String?
    var collectionType: String?
    var artistName: String?
    var trackName: String?
    var collectionName: String?
    var primaryGenreName: String?
    var releaseDate: String?
    var artistId: Int64?
    var collectionId: Int64?
    var trackId: Int64?
    var trackTimeMillis: Int64?
    var trackNumber: Int?
    var discNumber: Int?
    var trackCount: Int?
    var artworkUrl100: String?
}

enum MusicCatalogue {
    static let countries: [(key: String, name: String)] = [("FR", "France"), ("JP", "Japon"), ("US", "États-Unis")]

    static func search(_ query: String, mode: String, country: String) async throws -> CatalogPage {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2, clean.count <= 200 else { throw SyncError.message("Écrivez entre 2 et 200 caractères.") }
        let entity = mode == "title" ? "song" : (mode == "artist" ? "musicArtist" : "album")
        let path = "search?term=\(RemoteDownloads.encode(clean))&media=music&entity=\(entity)&limit=60"
        return try await load(path, country: country, kind: mode == "title" ? "song" : mode, heading: "Résultats pour « \(clean) »", parent: 0)
    }

    static func open(_ item: CatalogItem) async throws -> CatalogPage {
        guard let id = Int64(item.id) else { throw SyncError.message("Élément introuvable.") }
        if item.kind == "album" {
            return try await load("lookup?id=\(id)&entity=song&limit=200", country: item.country, kind: "song", heading: item.title + " · " + item.artist, parent: id)
        }
        return try await load("lookup?id=\(id)&entity=album&limit=200", country: item.country, kind: "album", heading: item.title + " · Albums et singles", parent: id)
    }

    private static func load(_ path: String, country: String, kind: String, heading: String, parent: Int64) async throws -> CatalogPage {
        guard let url = URL(string: "https://itunes.apple.com/" + path + "&country=" + country + "&lang=en_us") else { throw SyncError.message("Recherche impossible.") }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("Velours-iPhone/1.1", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 429 { throw SyncError.message("Trop de recherches : réessayez dans un instant.") }
        guard status == 200 else { throw SyncError.message("Le catalogue ne répond pas (\(status)). Vérifiez votre connexion Internet.") }
        let raw = try JSONDecoder().decode(CatalogRaw.self, from: data)
        var page = CatalogPage(heading: heading, kind: kind, country: country)
        var seen = Set<String>()
        for r in raw.results ?? [] {
            if parent > 0 && kind == "song" && r.wrapperType == "collection" && r.collectionId == parent { page.expected = r.trackCount ?? 0 }
            if parent > 0 && kind == "song" && r.collectionId != parent { continue }
            if parent > 0 && kind == "album" && r.artistId != parent { continue }
            var item: CatalogItem
            if kind == "song" {
                guard r.kind == "song", let id = r.trackId, id > 0 else { continue }
                item = CatalogItem(kind: "song", id: String(id), title: r.trackName ?? "", artist: r.artistName ?? "", album: r.collectionName ?? "", country: country)
                item.durationMs = r.trackTimeMillis ?? 0
                item.trackNumber = r.trackNumber ?? 0
                item.discNumber = max(1, r.discNumber ?? 1)
            } else if kind == "album" {
                guard r.wrapperType == "collection", r.collectionType == "Album", let id = r.collectionId, id > 0 else { continue }
                item = CatalogItem(kind: "album", id: String(id), title: r.collectionName ?? "", artist: r.artistName ?? "", country: country)
                item.count = r.trackCount ?? 0
                item.releaseDate = r.releaseDate ?? ""
            } else {
                guard r.wrapperType == "artist", let id = r.artistId, id > 0 else { continue }
                item = CatalogItem(kind: "artist", id: String(id), title: r.artistName ?? "", artist: r.artistName ?? "", genre: r.primaryGenreName ?? "", country: country)
            }
            item.artwork = r.artworkUrl100
            if item.title.trimmingCharacters(in: .whitespaces).isEmpty || !seen.insert(item.id).inserted { continue }
            page.items.append(item)
        }
        if parent > 0 && kind == "song" { page.items.sort { ($0.discNumber, $0.trackNumber) < ($1.discNumber, $1.trackNumber) } }
        if parent > 0 && kind == "album" { page.items.sort { $0.releaseDate > $1.releaseDate } }
        return page
    }
}

/// Liens YouTube collés : un par ligne (100 au plus), doublons ignorés.
enum YouTubeLinks {
    static func parse(_ text: String) -> (links: [String], invalid: Int) {
        let parts = text.components(separatedBy: CharacterSet(charactersIn: " \n\r\t;,")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var links: [String] = []
        var seen = Set<String>()
        var invalid = 0
        for part in parts {
            guard let id = videoID(part) else { invalid += 1; continue }
            if seen.insert(id).inserted { links.append("https://www.youtube.com/watch?v=" + id) }
        }
        return (Array(links.prefix(100)), invalid)
    }

    static func videoID(_ text: String) -> String? {
        var value = text
        if !value.lowercased().hasPrefix("http") { value = "https://" + value }
        guard let components = URLComponents(string: value), let host = components.host?.lowercased() else { return nil }
        func valid(_ id: String) -> String? {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
            return id.count == 11 && id.unicodeScalars.allSatisfy({ allowed.contains($0) }) ? id : nil
        }
        if host.hasSuffix("youtu.be") {
            return valid(components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).components(separatedBy: "/").first ?? "")
        }
        guard host.hasSuffix("youtube.com") else { return nil }
        if let v = components.queryItems?.first(where: { $0.name == "v" })?.value { return valid(v) }
        let segments = components.path.split(separator: "/").map { String($0) }
        if segments.count >= 2, ["shorts", "embed", "live", "v"].contains(segments[0]) { return valid(segments[1]) }
        return nil
    }
}
