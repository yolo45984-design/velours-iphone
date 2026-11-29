import Foundation
import AVFoundation
import MediaPlayer
import Combine
import UIKit

/// Lecteur Velours : file de lecture, aléatoire, répétition, écran verrouillé, clips vidéo.
@MainActor
final class PlayerModel: ObservableObject {
    @Published private(set) var queue: [UUID] = []
    @Published private(set) var index: Int = 0
    @Published private(set) var isPlaying = false
    @Published var showNowPlaying = false
    @Published private(set) var shuffle: Bool
    @Published private(set) var repeatMode: Int
    @Published private(set) var clipSong: Song? = nil
    @Published private(set) var clipPlayer: AVPlayer? = nil
    @Published private(set) var clipPlaying = false
    @Published var clipFullscreen = false
    @Published var message: String? = nil

    let store: LibraryStore
    private let audio = AudioEngine()
    private var original: [UUID] = []
    private var cancellables = Set<AnyCancellable>()
    private var clipEndObserver: AnyCancellable? = nil
    private var clipStatusObserver: AnyCancellable? = nil
    private var clipEnded = false
    private var spinBase: Double = 0
    private var spinStart: Date? = nil
    private var failures = 0
    private var loadedID: UUID? = nil
    private var resumeAfterInterruption = false
    private var artworkCache: (path: String, image: UIImage)? = nil

    init(store: LibraryStore) {
        self.store = store
        shuffle = store.settings.shuffle
        repeatMode = store.settings.repeatMode
        audio.apply(store.settings.equalizer)
        audio.onFinished = { [weak self] in self?.trackFinished() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        configureRemote()
        observeSystem()
    }

    // MARK: État

    var currentID: UUID? { queue.indices.contains(index) ? queue[index] : nil }
    var current: Song? { currentID.flatMap { store.song($0) } }
    var queueSongs: [Song] { store.items(queue) }
    var upNext: [Song] { index + 1 < queue.count ? store.items(Array(queue[(index + 1)...])) : [] }
    var isClipActive: Bool { clipSong != nil }
    /// Titre affiché : le clip en cours, sinon la musique.
    var displayed: Song? { clipSong ?? current }
    var anyPlaying: Bool { isClipActive ? clipPlaying : isPlaying }

    func position() -> Double {
        if isClipActive, let player = clipPlayer {
            let seconds = player.currentTime().seconds
            return seconds.isFinite ? max(0, seconds) : 0
        }
        return audio.position()
    }

    var duration: Double {
        if isClipActive, let item = clipPlayer?.currentItem {
            let seconds = item.duration.seconds
            return seconds.isFinite ? seconds : (clipSong?.duration ?? 0)
        }
        if audio.file == nil || loadedID != currentID { return current?.duration ?? 0 }
        return audio.duration
    }

    /// Vitesse du disque : 33⅓ tours (un tour en 1,8 s), 45 tours ou « détendue » (8 s).
    private var spinRate: Double {
        guard store.settings.animateVinyl else { return 0 }
        return 360 / max(1, min(30, store.settings.vinylSeconds))
    }

    /// Angle du vinyle à cet instant.
    func vinylAngle(at date: Date) -> Double {
        var angle = spinBase
        if let start = spinStart { angle += max(0, date.timeIntervalSince(start)) * spinRate }
        return angle.truncatingRemainder(dividingBy: 360)
    }

    /// Le réglage de vitesse a changé : on repart de l'angle actuel.
    func vinylSpeedChanged() {
        if let start = spinStart {
            spinBase = (spinBase + Date().timeIntervalSince(start) * spinRate).truncatingRemainder(dividingBy: 360)
            spinStart = Date()
        }
    }

    /// Fichier de la musique en cours (analyse de l'éclipse).
    var currentFilePath: String? {
        guard let song = current, loadedID == song.id else { return nil }
        return store.fileURL(song.file)?.path
    }

    /// Position de la musique (sans le clip).
    func musicPosition() -> Double { audio.position() }

    /// Avancée du morceau, de 0 à 1 (bras de la platine).
    func progressFraction() -> Double {
        guard !isClipActive else { return 0 }
        let total = duration
        return total > 0 ? max(0, min(1, audio.position() / total)) : 0
    }

    private func setPlaying(_ playing: Bool) {
        if playing && spinStart == nil { spinStart = Date() }
        if !playing, let start = spinStart {
            spinBase = (spinBase + Date().timeIntervalSince(start) * spinRate).truncatingRemainder(dividingBy: 360)
            spinStart = nil
        }
        isPlaying = playing
        updateNowPlaying()
    }

    private func activateSession() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    // MARK: Lecture de musique

    func play(_ songs: [Song], start: Song? = nil, shuffled: Bool? = nil) {
        guard !songs.isEmpty else { return }
        closeClip(resumeMusic: false)
        if let value = shuffled {
            shuffle = value
            store.updateSettings { $0.shuffle = value }
        }
        original = songs.map { $0.id }
        let startID: UUID = start?.id ?? (shuffle ? (original.randomElement() ?? original[0]) : original[0])
        if shuffle {
            var rest = original.filter { $0 != startID }
            rest.shuffle()
            queue = [startID] + rest
            index = 0
        } else {
            queue = original
            index = original.firstIndex(of: startID) ?? 0
        }
        failures = 0
        loadAndPlay()
    }

    func jump(to position: Int) {
        guard queue.indices.contains(position) else { return }
        closeClip(resumeMusic: false)
        index = position
        loadAndPlay()
    }

    private func loadAndPlay(at seconds: Double = 0, autoplay: Bool = true) {
        guard let song = current else { audio.unload(); loadedID = nil; setPlaying(false); return }
        guard let url = store.fileURL(song.file), FileManager.default.fileExists(atPath: url.path) else {
            skipBroken("Fichier introuvable : \(song.title)")
            return
        }
        do {
            try audio.load(url)
            loadedID = song.id
            if autoplay {
                activateSession()
                try audio.play(from: seconds)
                setPlaying(true)
            } else {
                if seconds > 0 { audio.seek(to: seconds) }
                setPlaying(false)
            }
            failures = 0
        } catch {
            skipBroken("Lecture impossible : \(song.title)")
        }
    }

    private func skipBroken(_ text: String) {
        message = text
        failures += 1
        if failures >= min(max(1, queue.count), 25) { setPlaying(false); return }
        if index + 1 < queue.count { index += 1; loadAndPlay() } else { setPlaying(false) }
    }

    func toggle() {
        if isClipActive { toggleClip(); return }
        if isPlaying { pause() } else { resume() }
    }

    func pause() {
        if isClipActive { if clipPlaying { toggleClip() }; return }
        audio.pause()
        setPlaying(false)
    }

    func resume() {
        if isClipActive { closeClip(resumeMusic: false) }
        guard let song = current else { return }
        if loadedID != song.id || audio.file == nil { loadAndPlay(); return }
        do {
            activateSession()
            try audio.resume()
            setPlaying(true)
        } catch {
            loadAndPlay(at: audio.position())
        }
    }

    func next() {
        if isClipActive { closeClip(resumeMusic: false) }
        guard !queue.isEmpty else { return }
        if index + 1 < queue.count {
            index += 1
        } else if repeatMode == 1 {
            index = 0
        } else {
            index = 0
            loadAndPlay(autoplay: false)
            return
        }
        loadAndPlay()
    }

    func previous() {
        if isClipActive { seek(to: 0); return }
        if position() > 3 || index == 0 { seek(to: 0); return }
        index -= 1
        loadAndPlay()
    }

    private func trackFinished() {
        if repeatMode == 2 { loadAndPlay(); return }
        if index + 1 < queue.count {
            index += 1
            loadAndPlay()
        } else if repeatMode == 1 {
            index = 0
            loadAndPlay()
        } else {
            audio.seek(to: 0)
            setPlaying(false)
        }
    }

    func seek(to seconds: Double) {
        if isClipActive, let player = clipPlayer {
            player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
            clipEnded = false
        } else {
            audio.seek(to: seconds)
        }
        updateNowPlaying()
    }

    func toggleShuffle() {
        shuffle.toggle()
        let value = shuffle
        store.updateSettings { $0.shuffle = value }
        guard let id = currentID else { return }
        if shuffle {
            var rest = queue.filter { $0 != id }
            rest.shuffle()
            queue = [id] + rest
            index = 0
        } else {
            if !original.isEmpty { queue = original }
            index = queue.firstIndex(of: id) ?? 0
        }
    }

    func cycleRepeat() {
        repeatMode = (repeatMode + 1) % 3
        let value = repeatMode
        store.updateSettings { $0.repeatMode = value }
    }

    func playNext(_ song: Song) {
        if queue.isEmpty { play([song]); return }
        queue.insert(song.id, at: min(index + 1, queue.count))
        if !original.contains(song.id) { original.append(song.id) }
        message = "« \(song.title) » sera lu ensuite."
    }

    func addToQueue(_ song: Song) {
        if queue.isEmpty { play([song]); return }
        queue.append(song.id)
        if !original.contains(song.id) { original.append(song.id) }
        message = "« \(song.title) » ajouté à la file."
    }

    func removeFromQueue(_ id: UUID) {
        guard let position = queue.firstIndex(of: id), position != index else { return }
        queue.remove(at: position)
        if position < index { index -= 1 }
    }

    func applyEqualizer() { audio.apply(store.settings.equalizer) }

    /// Titre supprimé de l'iPhone : on le retire aussi de la file.
    func forget(_ ids: Set<UUID>) {
        if let id = currentID, ids.contains(id) {
            audio.unload()
            loadedID = nil
            setPlaying(false)
        }
        let keep = queue.enumerated().filter { !ids.contains($0.element) }
        let currentPosition = keep.firstIndex(where: { $0.offset == index })
        queue = keep.map { $0.element }
        original.removeAll { ids.contains($0) }
        index = min(currentPosition ?? 0, max(0, queue.count - 1))
        if let clip = clipSong, ids.contains(clip.id) { closeClip(resumeMusic: false) }
    }

    // MARK: Clips vidéo

    func openClip(_ song: Song) {
        guard let url = store.fileURL(song.video), FileManager.default.fileExists(atPath: url.path) else {
            message = "Ce titre n'a pas encore de clip vidéo."
            return
        }
        if clipSong?.id == song.id, clipPlayer != nil { showNowPlaying = true; return }
        if isPlaying { audio.pause(); setPlaying(false) }
        closeClip(resumeMusic: false)
        activateSession()
        let player = AVPlayer(url: url)
        player.allowsExternalPlayback = true
        clipEndObserver = NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: player.currentItem)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.clipFinished() }
        // Lecture/pause faite depuis le plein écran ou l'image dans l'image : on suit l'état réel.
        clipStatusObserver = player.publisher(for: \.timeControlStatus, options: [.new])
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard let self = self, self.clipPlayer === player else { return }
                let playing = status != .paused
                if self.clipPlaying != playing { self.clipPlaying = playing; self.updateNowPlaying() }
                if playing && self.isPlaying { self.audio.pause(); self.setPlaying(false) }
            }
        clipPlayer = player
        clipSong = song
        clipEnded = false
        player.play()
        clipPlaying = true
        showNowPlaying = true
        updateNowPlaying()
    }

    func toggleClip() {
        guard let player = clipPlayer else { return }
        if clipPlaying {
            player.pause()
            clipPlaying = false
        } else {
            if clipEnded { player.seek(to: .zero); clipEnded = false }
            if isPlaying { audio.pause(); setPlaying(false) }
            activateSession()
            player.play()
            clipPlaying = true
        }
        updateNowPlaying()
    }

    private func clipFinished() {
        clipPlaying = false
        clipEnded = true
        updateNowPlaying()
    }

    /// Ferme le clip. `resumeMusic` : reprend la musique là où elle était.
    func closeClip(resumeMusic: Bool) {
        guard clipPlayer != nil || clipSong != nil else {
            if resumeMusic { resume() }
            return
        }
        clipPlayer?.pause()
        clipEndObserver = nil
        clipStatusObserver = nil
        clipFullscreen = false
        clipPlayer = nil
        clipSong = nil
        clipPlaying = false
        clipEnded = false
        if resumeMusic { resume() } else { updateNowPlaying() }
    }

    // MARK: Écran verrouillé, Centre de contrôle, écouteurs

    private func configureRemote() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { if self?.anyPlaying == false { self?.toggle() } }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let change = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let target = change.positionTime
            MainActor.assumeIsolated { self?.seek(to: target) }
            return .success
        }
    }

    private nonisolated static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        return MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    func updateNowPlaying() {
        guard let song = displayed else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyAlbumTitle: song.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position(),
            MPNowPlayingInfoPropertyPlaybackRate: anyPlaying ? 1.0 : 0.0
        ]
        if let path = store.fileURL(song.cover)?.path {
            if let cached = artworkCache, cached.path == path {
                info[MPMediaItemPropertyArtwork] = PlayerModel.artwork(cached.image)
            } else if let image = UIImage(contentsOfFile: path) {
                artworkCache = (path, image)
                info[MPMediaItemPropertyArtwork] = PlayerModel.artwork(image)
            }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: Appels, écouteurs débranchés, changement de sortie

    private func observeSystem() {
        let center = NotificationCenter.default
        center.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in self?.handleInterruption(note) }
            .store(in: &cancellables)
        center.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in self?.handleRouteChange(note) }
            .store(in: &cancellables)
        center.publisher(for: .AVAudioEngineConfigurationChange, object: audio.engine)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.handleEngineChange() }
            .store(in: &cancellables)
        center.publisher(for: UIApplication.didEnterBackgroundNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.store.saveNow() }
            .store(in: &cancellables)
    }

    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            if isPlaying {
                audio.pause()
                setPlaying(false)
                resumeAfterInterruption = true
            }
            if clipPlaying { clipPlayer?.pause(); clipPlaying = false }
        } else {
            audio.invalidate()
            let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            if resumeAfterInterruption && AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume) {
                resume()
            }
            resumeAfterInterruption = false
        }
    }

    private func handleRouteChange(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        if reason == .oldDeviceUnavailable {
            if isPlaying { pause() }
            if clipPlaying { toggleClip() }
        }
    }

    private func handleEngineChange() {
        let wasPlaying = isPlaying
        audio.invalidate()
        if wasPlaying {
            do { try audio.resume() } catch { setPlaying(false) }
        }
    }
}
