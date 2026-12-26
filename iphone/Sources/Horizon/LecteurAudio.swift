import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Lecture des sons, y compris écran verrouillé.
@MainActor @Observable
final class LecteurAudio {
    private(set) var element: Element?
    private(set) var joue = false
    private(set) var position = 0.0
    private(set) var duree = 0.0

    private var file: [Element] = []
    @ObservationIgnored private let lecteur = AVPlayer()
    @ObservationIgnored private var pret = false

    func lire(_ element: Element, parmi file: [Element]) {
        preparer()
        self.file = file
        self.element = element
        position = 0
        duree = element.duree ?? 0
        lecteur.replaceCurrentItem(with: AVPlayerItem(url: element.url))
        reprendre()
    }

    func basculer() { joue ? pause() : reprendre() }

    func reprendre() {
        guard element != nil else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if duree > 0, position >= duree - 0.5 { aller(a: 0) }
        lecteur.play()
        joue = true
        publier()
    }

    func pause() {
        lecteur.pause()
        joue = false
        publier()
    }

    func aller(a secondes: Double) {
        position = secondes
        lecteur.seek(to: CMTime(seconds: secondes, preferredTimescale: 600))
        publier()
    }

    /// Passe au son suivant (1) ou précédent (-1). Renvoie faux au bout de la liste.
    @discardableResult
    func decaler(_ pas: Int) -> Bool {
        guard let element, let i = file.firstIndex(where: { $0.id == element.id }), file.indices.contains(i + pas) else { return false }
        lire(file[i + pas], parmi: file)
        return true
    }

    func fermer() {
        pause()
        lecteur.replaceCurrentItem(with: nil)
        element = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func preparer() {
        guard !pret else { return }
        pret = true
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        _ = lecteur.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] temps in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.position = temps.seconds
                if let d = self.lecteur.currentItem?.duration.seconds, d.isFinite, abs(d - self.duree) > 0.5 {
                    self.duree = d
                    self.publier()
                }
            }
        }
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let fini = note.object as? AVPlayerItem
            MainActor.assumeIsolated {
                guard let self, let fini, fini === self.lecteur.currentItem else { return }
                if !self.decaler(1) { self.pause() }
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let debut = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            MainActor.assumeIsolated { if debut { self?.pause() } }
        }
        let commandes = MPRemoteCommandCenter.shared()
        brancher(commandes.playCommand) { $0.reprendre() }
        brancher(commandes.pauseCommand) { $0.pause() }
        brancher(commandes.togglePlayPauseCommand) { $0.basculer() }
        brancher(commandes.nextTrackCommand) { $0.decaler(1) }
        brancher(commandes.previousTrackCommand) { $0.decaler(-1) }
        commandes.changePlaybackPositionCommand.addTarget { [weak self] evenement in
            guard let temps = (evenement as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.aller(a: temps) }
            return .success
        }
    }

    private func brancher(_ commande: MPRemoteCommand, _ action: @escaping @MainActor (LecteurAudio) -> Void) {
        commande.addTarget { [weak self] _ in
            Task { @MainActor in if let self { action(self) } }
            return .success
        }
    }

    private func publier() {
        guard let element else { return }
        var infos: [String: Any] = [
            MPMediaItemPropertyTitle: element.titre,
            MPMediaItemPropertyArtist: element.auteur,
            MPMediaItemPropertyPlaybackDuration: duree,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: joue ? 1.0 : 0.0,
        ]
        if let image = UIImage(contentsOfFile: element.miniature.path) {
            infos[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = infos
    }
}
