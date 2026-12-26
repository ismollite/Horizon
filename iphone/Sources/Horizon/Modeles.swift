import Foundation

enum Genre: String, Codable, CaseIterable {
    case video, son
    var nom: String { self == .video ? "Vidéo" : "Son" }
}

/// Ce que le moteur sait d'un lien avant de télécharger.
struct Apercu: Codable, Hashable {
    var lien: String
    var site: String
    var source: String
    var titre: String
    var auteur: String
    var duree: Double?
    var miniature: String?
    var video: Bool
    var son: Bool
    var qualites: [Int]
    var tailles: [String: Int]

    func taille(_ genre: Genre, _ qualite: Int) -> Int? { tailles[genre == .son ? "son" : String(qualite)] }
}

/// Un téléchargement demandé, en cours ou en échec.
struct Travail: Codable, Identifiable {
    enum Etat: Codable, Equatable {
        case attente
        case encours(Double?)
        case finition
        case echec(String)
    }

    var id = UUID()
    var apercu: Apercu
    var genre: Genre
    var qualite: Int
    var etat: Etat = .attente
    var detail = ""

    var echoue: Bool { if case .echec = etat { true } else { false } }
}

/// Un fichier terminé, rangé dans la bibliothèque.
struct Element: Codable, Identifiable, Hashable {
    var id = UUID()
    var fichier: String
    var titre: String
    var auteur: String
    var site: String
    var lien: String
    var source: String
    var genre: Genre
    var duree: Double?
    var taille: Int
    var date = Date()
    var dansPhotos = false

    var url: URL { Dossiers.documents.appendingPathComponent(fichier) }
    var miniature: URL { Dossiers.miniatures.appendingPathComponent(id.uuidString + ".jpg") }

    var resume: String {
        [auteur.isEmpty ? site : auteur, duree.map(Format.duree), Format.taille(taille)].compactMap { $0 }.joined(separator: " · ")
    }
}

enum Format {
    static func duree(_ secondes: Double) -> String {
        guard secondes.isFinite, secondes >= 0 else { return "0:00" }
        let s = Int(secondes.rounded())
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func taille(_ octets: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(octets), countStyle: .file)
    }

    /// Un nom de fichier lisible dans l'app Fichiers.
    static func nomDeFichier(_ titre: String) -> String {
        let interdits = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        let propre = titre.components(separatedBy: interdits).joined(separator: " ")
            .split(separator: " ").joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return propre.isEmpty ? "Horizon" : String(propre.prefix(70)).trimmingCharacters(in: .whitespaces)
    }
}

enum Dossiers {
    /// Visible dans Fichiers > Sur mon iPhone > Horizon.
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private static let prive = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    static let miniatures = creer(prive.appendingPathComponent("miniatures"))
    static let moteur = creer(prive.appendingPathComponent("moteur"))
    static let cache = creer(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("yt-dlp"))
    static let travaux = FileManager.default.temporaryDirectory.appendingPathComponent("travaux")
    static let registre = creer(prive).appendingPathComponent("bibliotheque.json")

    private static func creer(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Une adresse libre, sans écraser un fichier du même nom.
    static func libre(_ nom: String, _ ext: String) -> URL {
        var url = documents.appendingPathComponent("\(nom).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = documents.appendingPathComponent("\(nom) \(n).\(ext)")
            n += 1
        }
        return url
    }
}

enum Reglage {
    static let versPhotos = "versPhotos"
    static let sansCopie = "sansCopie"
    static let genre = "dernierGenre"
    static let qualite = "derniereQualite"
}
