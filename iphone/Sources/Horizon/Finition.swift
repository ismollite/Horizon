import AVFoundation
import Photos
import UIKit

/// Réunit l'image et le son, puis ajoute la vidéo à Photos.
enum Finition {
    static func assembler(_ sources: [URL], pour travail: Travail, image: Data?, dans dossier: URL) async throws -> URL {
        guard let premiere = sources.first else { throw Souci(message: "Le téléchargement n’a donné aucun fichier.") }
        if travail.genre == .son, premiere.pathExtension == "mp3" { return premiere }

        let composition = AVMutableComposition()
        var types: Set<AVMediaType> = []
        for source in sources {
            let fichier = AVURLAsset(url: source, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            for type in [AVMediaType.video, .audio] where !types.contains(type) && (type == .audio || travail.genre == .video) {
                guard let piste = try await fichier.loadTracks(withMediaType: type).first,
                      let place = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)
                else { continue }
                let (plage, orientation) = try await piste.load(.timeRange, .preferredTransform)
                try place.insertTimeRange(plage, of: piste, at: .zero)
                if type == .video { place.preferredTransform = orientation }
                types.insert(type)
            }
        }
        guard types.contains(travail.genre == .video ? .video : .audio) else {
            throw Souci(message: "L’iPhone ne sait pas lire le fichier fourni par ce site.")
        }

        let video = travail.genre == .video
        let sortie = dossier.appendingPathComponent(video ? "final.mp4" : "final.m4a")
        let infos = etiquettes(travail.apercu, image: image)
        do {
            try await exporter(composition, AVAssetExportPresetPassthrough, vers: sortie, video ? .mp4 : .m4a, infos)
        } catch {
            // copie directe refusée : on convertit
            try await exporter(composition, video ? AVAssetExportPresetHighestQuality : AVAssetExportPresetAppleM4A, vers: sortie, video ? .mp4 : .m4a, infos)
        }
        return sortie
    }

    private static func exporter(_ source: AVAsset, _ qualite: String, vers sortie: URL, _ type: AVFileType, _ etiquettes: [AVMetadataItem]) async throws {
        try? FileManager.default.removeItem(at: sortie)
        guard let export = AVAssetExportSession(asset: source, presetName: qualite), export.supportedFileTypes.contains(type) else {
            throw Souci(message: "L’iPhone ne peut pas convertir ce fichier.")
        }
        export.outputURL = sortie
        export.outputFileType = type
        export.metadata = etiquettes
        export.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (suite: CheckedContinuation<Void, Never>) in
            export.exportAsynchronously { suite.resume() }
        }
        guard export.status == .completed else {
            throw export.error ?? Souci(message: "La préparation du fichier a échoué.")
        }
    }

    private static func etiquettes(_ apercu: Apercu, image: Data?) -> [AVMetadataItem] {
        func etiquette(_ id: AVMetadataIdentifier, _ valeur: NSCopying & NSObjectProtocol) -> AVMetadataItem {
            let e = AVMutableMetadataItem()
            e.identifier = id
            e.value = valeur
            e.extendedLanguageTag = "und"
            return e
        }
        var liste = [etiquette(.commonIdentifierTitle, apercu.titre as NSString)]
        if !apercu.auteur.isEmpty { liste.append(etiquette(.commonIdentifierArtist, apercu.auteur as NSString)) }
        if let image { liste.append(etiquette(.commonIdentifierArtwork, image as NSData)) }
        return liste
    }

    /// Ajoute une vidéo à la galerie. La première fois, iOS demande l'autorisation.
    static func ajouterAuxPhotos(_ url: URL) async throws {
        let droit = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard droit == .authorized || droit == .limited else {
            throw Souci(message: "Horizon n’a pas accès à Photos. Autorise-le dans Réglages > Apps > Horizon.")
        }
        var fichier = url
        if !UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(url.path) {
            fichier = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
            try await exporter(AVURLAsset(url: url), AVAssetExportPresetHighestQuality, vers: fichier, .mp4, [])
        }
        defer { if fichier != url { try? FileManager.default.removeItem(at: fichier) } }
        let aAjouter = fichier
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: aAjouter, options: nil)
        }
    }

    /// Télécharge l'image de présentation, réduite pour rester légère.
    static func image(_ adresse: String?) async -> Data? {
        guard let adresse, let url = URL(string: adresse), url.scheme == "https",
              let (donnees, _) = try? await URLSession.shared.data(from: url), let image = UIImage(data: donnees) else { return nil }
        let echelle = min(1, 600 / max(image.size.width, image.size.height, 1))
        let taille = CGSize(width: image.size.width * echelle, height: image.size.height * echelle)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: taille, format: format).jpegData(withCompressionQuality: 0.8) { _ in
            image.draw(in: CGRect(origin: .zero, size: taille))
        }
    }
}
