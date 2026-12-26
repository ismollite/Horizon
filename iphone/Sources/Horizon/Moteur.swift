import CPython
import Foundation
import WebKit

/// Erreur dont le message est écrit pour être lu par l'utilisateur.
struct Souci: LocalizedError {
    var message: String
    var annule = false
    var errorDescription: String? { message }
}

/// Avancement envoyé par le moteur pendant un téléchargement.
struct Avance: Decodable {
    var avance: Double?
    var vitesse: Double?
    var reste: Double?
}

/// yt-dlp, exécuté par le Python embarqué dans l'app.
final class Moteur: @unchecked Sendable {
    static let partage = Moteur()

    private let verrou = NSLock()
    private var version: String?
    private var panne: Souci?

    private struct Reponse<R: Decodable>: Decodable {
        var ok: R?
        var erreur: String?
        var annule: Bool?
    }
    private struct Version: Decodable { var version: String }
    struct MiseAJour: Decodable { var version: String; var nouvelle: Bool }
    private struct Fichiers: Decodable { var fichiers: [String] }

    func analyser(_ texte: String) async throws -> Apercu {
        try await appeler("analyser", ["texte": texte])
    }

    func telecharger(_ travail: Travail, dans dossier: URL, suivre: @escaping @Sendable (Avance) -> Void) async throws -> [URL] {
        let id = travail.id.uuidString
        Suivi.partage.ouvrir(id, suivre)
        defer { Suivi.partage.fermer(id) }
        let r: Fichiers = try await appeler("telecharger", [
            "travail": id, "lien": travail.apercu.lien, "genre": travail.genre.rawValue,
            "hauteur": travail.qualite, "dossier": dossier.path,
        ])
        return r.fichiers.map { URL(fileURLWithPath: $0) }
    }

    func annuler(_ id: UUID) { Suivi.partage.annuler(id.uuidString) }

    func mettreAJour() async throws -> MiseAJour {
        try await appeler("mettre_a_jour", ["dossier": Dossiers.moteur.path])
    }

    func versionActuelle() async throws -> String {
        try await surUnFil { try self.preparer() }
    }

    // MARK: - Appels

    private func appeler<R: Decodable>(_ fonction: String, _ arguments: [String: Any]) async throws -> R {
        let json = String(decoding: try JSONSerialization.data(withJSONObject: arguments), as: UTF8.self)
        let texte = try await surUnFil {
            _ = try self.preparer()
            return try Self.executer(fonction, json)
        }
        return try Self.lire(texte)
    }

    /// yt-dlp a besoin d'une pile plus grande que celle des fils ordinaires, et bloque le sien.
    private func surUnFil(_ travail: @escaping () throws -> String) async throws -> String {
        try await withCheckedThrowingContinuation { suite in
            let fil = Thread { suite.resume(with: Result { try travail() }) }
            fil.stackSize = 8 << 20
            fil.qualityOfService = .userInitiated
            fil.start()
        }
    }

    private static func executer(_ fonction: String, _ json: String) throws -> String {
        guard let reponse = hz_appeler(fonction, json) else { throw Souci(message: "Le moteur ne répond pas. Ferme l’app et rouvre-la.") }
        defer { free(reponse) }
        return String(cString: reponse)
    }

    private static func lire<R: Decodable>(_ texte: String) throws -> R {
        let r = try JSONDecoder().decode(Reponse<R>.self, from: Data(texte.utf8))
        if let ok = r.ok { return ok }
        throw Souci(message: r.erreur ?? "Réponse inattendue du moteur.", annule: r.annule ?? false)
    }

    // MARK: - Démarrage

    private func preparer() throws -> String {
        verrou.lock()
        defer { verrou.unlock() }
        if let version { return version }
        if let panne { throw panne }
        do {
            let v = try demarrer()
            version = v
            return v
        } catch {
            let p = Souci(message: "Le moteur n’a pas démarré : \(error.localizedDescription)")
            panne = p
            throw p
        }
    }

    private func demarrer() throws -> String {
        let app = Bundle.main.bundleURL
        let python = app.appendingPathComponent("python")
        let bibliotheque = python.appendingPathComponent("lib/python3.14")
        let maj = Self.miseAJourInstallee(embarquee: python.appendingPathComponent("version.txt"))
        let chemins = [bibliotheque, bibliotheque.appendingPathComponent("lib-dynload"), python.appendingPathComponent("app")]
            + (maj.map { [$0] } ?? []) + [python.appendingPathComponent("paquets")]

        var erreur = [CChar](repeating: 0, count: 1024)
        let copies = chemins.map { strdup($0.path) }
        defer { copies.forEach { free($0) } }
        let pointeurs: [UnsafePointer<CChar>?] = copies.map { UnsafePointer<CChar>($0) }
        let code = hz_demarrer(
            app.appendingPathComponent("Frameworks/Python.framework/Python").path, python.path,
            Bundle.main.executablePath ?? app.path, pointeurs, Int32(pointeurs.count), &erreur, Int32(erreur.count))
        guard code == 0 else { throw Souci(message: String(cString: erreur)) }

        let arguments: [String: Any] = [
            "evenement": Self.adresse(surEvenement), "javascript": Self.adresse(surJavaScript), "liberer": Self.adresse(surLiberation),
            "cache": Dossiers.cache.path,
        ]
        let json = String(decoding: try JSONSerialization.data(withJSONObject: arguments), as: UTF8.self)
        do {
            let v: Version = try Self.lire(try Self.executer("brancher", json))
            return v.version
        } catch {
            // une mise à jour défectueuse ne doit pas condamner l'app : on revient au moteur d'origine
            guard let maj else { throw error }
            try? FileManager.default.removeItem(at: maj)
            throw Souci(message: "la mise à jour était défectueuse et a été retirée. Ferme l’app et rouvre-la.")
        }
    }

    private static func adresse<F>(_ fonction: F) -> Int {
        Int(bitPattern: unsafeBitCast(fonction, to: UnsafeRawPointer.self))
    }

    private static func miseAJourInstallee(embarquee: URL) -> URL? {
        let origine = ((try? String(contentsOf: embarquee, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let dossiers = (try? FileManager.default.contentsOfDirectory(at: Dossiers.moteur, includingPropertiesForKeys: nil)) ?? []
        let versions = dossiers.filter { !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedAscending }
        for ancienne in versions.dropLast() { try? FileManager.default.removeItem(at: ancienne) }
        guard let derniere = versions.last else { return nil }
        if derniere.lastPathComponent.compare(origine, options: .numeric) == .orderedDescending { return derniere }
        try? FileManager.default.removeItem(at: derniere)
        return nil
    }
}

// MARK: - Rappels depuis Python

private let surEvenement: @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Int32 = { travail, json in
    guard let travail, let json else { return 0 }
    return Suivi.partage.recevoir(String(cString: travail), Data(String(cString: json).utf8)) ? 1 : 0
}

private let surJavaScript: @convention(c) (UnsafePointer<CChar>?) -> UnsafeMutableRawPointer? = { code in
    guard let code, let copie = strdup(SolveurWeb.executer(String(cString: code))) else { return nil }
    return UnsafeMutableRawPointer(copie)
}

private let surLiberation: @convention(c) (UnsafeMutableRawPointer?) -> Void = { free($0) }

/// Relie les téléchargements en cours à l'interface, depuis n'importe quel fil.
private final class Suivi: @unchecked Sendable {
    static let partage = Suivi()
    private let verrou = NSLock()
    private var suivis: [String: @Sendable (Avance) -> Void] = [:]
    private var annules: Set<String> = []

    func ouvrir(_ id: String, _ suivre: @escaping @Sendable (Avance) -> Void) {
        verrou.withLock { suivis[id] = suivre }
    }

    func fermer(_ id: String) {
        verrou.withLock {
            suivis[id] = nil
            annules.remove(id)
        }
    }

    func annuler(_ id: String) {
        verrou.withLock { _ = annules.insert(id) }
    }

    /// Renvoie vrai si le téléchargement doit s'arrêter.
    func recevoir(_ id: String, _ json: Data) -> Bool {
        let (suivre, annule) = verrou.withLock { (suivis[id], annules.contains(id)) }
        if !annule, let avance = try? JSONDecoder().decode(Avance.self, from: json) { suivre?(avance) }
        return annule
    }
}

/// Exécute les vérifications JavaScript de YouTube dans un navigateur isolé, sans cookies ni affichage.
private enum SolveurWeb {
    private final class Boite: @unchecked Sendable {
        var page: WKWebView?
        var reponse: [String: String] = ["erreur": "délai dépassé"]
    }

    /// À appeler hors du fil principal : attend le résultat.
    static func executer(_ code: String) -> String {
        let boite = Boite()
        let attente = DispatchSemaphore(value: 0)
        let corps = "const s=[];const console={log:x=>s.push(String(x))};\(code)\nreturn s.join('\\n');"
        DispatchQueue.main.async {
            let reglages = WKWebViewConfiguration()
            reglages.websiteDataStore = .nonPersistent()
            let page = WKWebView(frame: .zero, configuration: reglages)
            boite.page = page
            page.callAsyncJavaScript(corps, arguments: [:], in: nil, in: .page) { resultat in
                switch resultat {
                case .success(let valeur): boite.reponse = ["sortie": valeur as? String ?? ""]
                case .failure(let erreur): boite.reponse = ["erreur": erreur.localizedDescription]
                }
                boite.page = nil
                attente.signal()
            }
        }
        let fini = attente.wait(timeout: .now() + 45) == .success
        let reponse = fini ? boite.reponse : ["erreur": "délai dépassé"]
        let json = (try? JSONSerialization.data(withJSONObject: reponse)) ?? Data("{\"erreur\":\"\"}".utf8)
        return String(decoding: json, as: UTF8.self)
    }
}
