import Foundation
import Observation
import UIKit

@MainActor @Observable
final class Bibliotheque {
    private(set) var elements: [Element] = []
    private(set) var travaux: [Travail] = []
    /// Message à montrer une fois, par exemple si Photos refuse la vidéo.
    var annonce: String?

    private var actifs: Set<UUID> = []
    private var arrierePlan = UIBackgroundTaskIdentifier.invalid
    private let simultanes = 2

    private struct Registre: Codable {
        var elements: [Element]
        var travaux: [Travail]
    }

    init() {
        try? FileManager.default.removeItem(at: Dossiers.travaux)
        guard let donnees = try? Data(contentsOf: Dossiers.registre), let r = try? JSONDecoder().decode(Registre.self, from: donnees) else { return }
        // un fichier supprimé depuis l'app Fichiers disparaît aussi d'ici
        elements = r.elements.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        travaux = r.travaux.map {
            var t = $0
            if !t.echoue { t.etat = .echec("Interrompu à la fermeture de l’app.") }
            return t
        }
    }

    func existant(_ apercu: Apercu, _ genre: Genre) -> Element? {
        elements.first { $0.source == apercu.source && $0.genre == genre }
    }

    // MARK: - Téléchargements

    func lancer(_ apercu: Apercu, _ genre: Genre, _ qualite: Int) {
        travaux.insert(Travail(apercu: apercu, genre: genre, qualite: qualite), at: 0)
        avancer()
    }

    func reessayer(_ travail: Travail) {
        changer(travail.id) { $0.etat = .attente }
        avancer()
    }

    func retirer(_ travail: Travail) {
        if actifs.contains(travail.id) { Moteur.partage.annuler(travail.id) }
        travaux.removeAll { $0.id == travail.id }
        avancer()
    }

    private func changer(_ id: UUID, _ action: (inout Travail) -> Void) {
        guard let i = travaux.firstIndex(where: { $0.id == id }) else { return }
        action(&travaux[i])
    }

    /// Lance les téléchargements en attente et tient l'iPhone éveillé tant qu'il y en a.
    private func avancer() {
        for travail in travaux.reversed() where actifs.count < simultanes && travail.etat == .attente && !actifs.contains(travail.id) {
            actifs.insert(travail.id)
            changer(travail.id) { $0.etat = .encours(nil) }
            Task {
                await executer(travail)
                actifs.remove(travail.id)
                avancer()
            }
        }
        sauver()
        UIApplication.shared.isIdleTimerDisabled = !actifs.isEmpty
        if actifs.isEmpty {
            finirArrierePlan()
        } else if arrierePlan == .invalid {
            // iOS laisse environ trente secondes pour terminer après avoir quitté l'app
            arrierePlan = UIApplication.shared.beginBackgroundTask { [weak self] in
                MainActor.assumeIsolated { self?.finirArrierePlan() }
            }
        }
    }

    private func finirArrierePlan() {
        guard arrierePlan != .invalid else { return }
        UIApplication.shared.endBackgroundTask(arrierePlan)
        arrierePlan = .invalid
    }

    private func executer(_ travail: Travail) async {
        let dossier = Dossiers.travaux.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dossier) }
        do {
            try verifierPlace(travail)
            try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
            async let miniature = Finition.image(travail.apercu.miniature)
            let sources = try await Moteur.partage.telecharger(travail, dans: dossier) { avance in
                Task { @MainActor in
                    self.changer(travail.id) {
                        guard case .encours = $0.etat else { return }
                        $0.etat = .encours(avance.avance)
                        $0.detail = Self.detail(avance)
                    }
                }
            }
            changer(travail.id) { $0.etat = .finition }
            let image = await miniature
            let final = try await Finition.assembler(sources, pour: travail, image: image, dans: dossier)
            guard travaux.contains(where: { $0.id == travail.id }) else { return } // annulé entre-temps
            let element = try ranger(final, travail, image)
            travaux.removeAll { $0.id == travail.id }
            sauver()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            if element.genre == .video, Self.actif(Reglage.versPhotos, sinon: true) {
                await envoyerVersPhotos(element, puisRetirer: Self.actif(Reglage.sansCopie, sinon: false))
            }
        } catch {
            if (error as? Souci)?.annule == true { return }
            changer(travail.id) { $0.etat = .echec(error.localizedDescription) }
        }
    }

    private static func actif(_ cle: String, sinon defaut: Bool) -> Bool {
        UserDefaults.standard.object(forKey: cle) as? Bool ?? defaut
    }

    private static func detail(_ a: Avance) -> String {
        [a.vitesse.map { Format.taille(Int($0)) + "/s" }, a.reste.map { "reste " + Format.duree($0) }].compactMap { $0 }.joined(separator: " · ")
    }

    private func verifierPlace(_ travail: Travail) throws {
        guard let taille = travail.apercu.taille(travail.genre, travail.qualite),
              let libre = try? Dossiers.documents.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
        else { return }
        // le temps de réunir l'image et le son, puis de copier vers Photos, il faut deux à trois fois la taille
        if libre < Int64(taille) * 3 { throw Souci(message: "Pas assez de place sur l’iPhone : il faut environ \(Format.taille(taille * 3)).") }
    }

    private func ranger(_ fichier: URL, _ travail: Travail, _ image: Data?) throws -> Element {
        let destination = Dossiers.libre(Format.nomDeFichier(travail.apercu.titre), fichier.pathExtension)
        try FileManager.default.moveItem(at: fichier, to: destination)
        let taille = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let a = travail.apercu
        let element = Element(fichier: destination.lastPathComponent, titre: a.titre, auteur: a.auteur, site: a.site, lien: a.lien,
                              source: a.source, genre: travail.genre, duree: a.duree, taille: taille)
        try? image?.write(to: element.miniature)
        elements.insert(element, at: 0)
        return element
    }

    // MARK: - Fichiers terminés

    func envoyerVersPhotos(_ element: Element, puisRetirer: Bool = false) async {
        do {
            try await Finition.ajouterAuxPhotos(element.url)
            if puisRetirer {
                supprimer(element)
            } else if let i = elements.firstIndex(where: { $0.id == element.id }) {
                elements[i].dansPhotos = true
                sauver()
            }
        } catch {
            annonce = "« \(element.titre) » est dans Horizon, mais pas dans Photos. \(error.localizedDescription)"
        }
    }

    func supprimer(_ element: Element) {
        try? FileManager.default.removeItem(at: element.url)
        try? FileManager.default.removeItem(at: element.miniature)
        elements.removeAll { $0.id == element.id }
        sauver()
    }

    private func sauver() {
        guard let donnees = try? JSONEncoder().encode(Registre(elements: elements, travaux: travaux)) else { return }
        try? donnees.write(to: Dossiers.registre, options: .atomic)
    }
}
