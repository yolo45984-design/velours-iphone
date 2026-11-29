import Foundation
import AVFoundation
import UIKit

/// Import de musiques depuis l'app Fichiers (iCloud Drive, clé USB, dossier « À importer »…).
@MainActor
final class Importer: ObservableObject {
    @Published var working = false
    @Published var message: String? = nil

    private let store: LibraryStore
    static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "aifc", "flac", "caf", "alac", "m4b"]
    static let videoExtensions: Set<String> = ["mp4", "m4v", "mov"]

    init(store: LibraryStore) { self.store = store }

    func importFiles(_ urls: [URL]) async {
        working = true
        defer { working = false }
        var songs: [Song] = []
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard Importer.audioExtensions.contains(url.pathExtension.lowercased()) else { continue }
            if let song = await importOne(url, move: false) { songs.append(song) }
        }
        finish(songs, total: urls.count)
    }

    /// Fichiers déposés dans Fichiers › Sur mon iPhone › Velours › À importer.
    func importInbox(silent: Bool = false) async {
        let urls = (try? FileManager.default.contentsOfDirectory(at: store.inbox, includingPropertiesForKeys: nil)) ?? []
        let audio = urls.filter { Importer.audioExtensions.contains($0.pathExtension.lowercased()) }
        guard !audio.isEmpty else {
            if !silent { message = "Le dossier « À importer » est vide. Déposez-y vos musiques depuis l'app Fichiers." }
            return
        }
        working = true
        defer { working = false }
        var songs: [Song] = []
        for url in audio {
            if let song = await importOne(url, move: true) { songs.append(song) }
        }
        finish(songs, total: audio.count)
    }

    private func finish(_ songs: [Song], total: Int) {
        if !songs.isEmpty { store.addSongs(songs) }
        if songs.isEmpty {
            message = "Aucune musique importée. Formats acceptés : MP3, M4A, AAC, WAV, AIFF, FLAC."
        } else if songs.count < total {
            message = "\(songs.count) musique(s) importée(s) · \(total - songs.count) fichier(s) ignoré(s)."
        } else {
            message = "\(songs.count) musique(s) importée(s)."
        }
    }

    private func importOne(_ url: URL, move: Bool) async -> Song? {
        var song = Song()
        let ext = url.pathExtension.lowercased()
        let target = "Music/\(song.id.uuidString).\(ext.isEmpty ? "m4a" : ext)"
        guard let destination = store.fileURL(target) else { return nil }
        do {
            if move { try FileManager.default.moveItem(at: url, to: destination) }
            else { try FileManager.default.copyItem(at: url, to: destination) }
        } catch {
            return nil
        }
        song.file = target
        song.title = url.deletingPathExtension().lastPathComponent
        if let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path), let size = attributes[.size] as? NSNumber {
            song.fileSize = size.int64Value
        }
        let asset = AVURLAsset(url: destination)
        if let duration = try? await asset.load(.duration), duration.seconds.isFinite {
            song.duration = duration.seconds
        }
        if let items = try? await asset.load(.commonMetadata) {
            for item in items {
                guard let key = item.commonKey else { continue }
                if key == .commonKeyTitle, let value = try? await item.load(.stringValue), !value.isEmpty {
                    song.title = value
                } else if key == .commonKeyArtist, let value = try? await item.load(.stringValue), !value.isEmpty {
                    song.artist = value
                } else if key == .commonKeyAlbumName, let value = try? await item.load(.stringValue), !value.isEmpty {
                    song.album = value
                } else if key == .commonKeyArtwork, song.cover == nil, let data = try? await item.load(.dataValue),
                          let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.88) {
                    let cover = "Covers/\(song.id.uuidString).jpg"
                    if let coverURL = store.fileURL(cover), (try? jpeg.write(to: coverURL)) != nil { song.cover = cover }
                }
            }
        }
        return song
    }

    /// Associe un clip vidéo (MP4, MOV) choisi dans Fichiers à un titre.
    func importClip(_ url: URL, for songID: UUID) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()
        guard Importer.videoExtensions.contains(ext) else {
            message = "Choisissez une vidéo MP4, M4V ou MOV."
            return
        }
        let target = "Clips/\(songID.uuidString)-\(Int(Date().timeIntervalSince1970)).\(ext)"
        guard let destination = store.fileURL(target) else { return }
        do {
            try FileManager.default.copyItem(at: url, to: destination)
            var size: Int64 = 0
            if let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path), let number = attributes[.size] as? NSNumber { size = number.int64Value }
            if let old = store.song(songID)?.video, let oldURL = store.fileURL(old) { try? FileManager.default.removeItem(at: oldURL) }
            store.attachClip(songID, relative: target, size: size)
            message = "Clip vidéo ajouté."
        } catch {
            message = "Impossible de copier ce clip : \(error.localizedDescription)"
        }
    }
}
