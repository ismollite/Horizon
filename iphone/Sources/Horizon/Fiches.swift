import AVKit
import SwiftUI

/// L'aperçu d'un lien : ce que c'est, et sous quelle forme le garder.
struct FicheApercu: View {
    var texte: String
    @Environment(\.dismiss) private var fermer
    @Environment(Bibliotheque.self) private var bibliotheque
    @AppStorage(Reglage.genre) private var genre = Genre.video
    @AppStorage(Reglage.qualite) private var qualitePreferee = 1080
    @AppStorage(Reglage.versPhotos) private var versPhotos = true
    @State private var apercu: Apercu?
    @State private var erreur: String?
    @State private var essai = 0

    var body: some View {
        NavigationStack {
            Group {
                if let apercu {
                    formulaire(apercu)
                } else if let erreur {
                    ContentUnavailableView {
                        Label("Lien impossible à ouvrir", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(erreur)
                    } actions: {
                        Button("Réessayer") {
                            self.erreur = nil
                            essai += 1
                        }
                    }
                } else {
                    ProgressView("Recherche de la publication").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Télécharger")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
            }
        }
        .presentationDetents([.medium, .large])
        .task(id: essai) {
            do { apercu = try await Moteur.partage.analyser(texte) } catch {
                if !Task.isCancelled { erreur = error.localizedDescription }
            }
        }
    }

    private func genreRetenu(_ a: Apercu) -> Genre { !a.video ? .son : !a.son ? .video : genre }

    /// La qualité préférée, ou la meilleure en dessous si la vidéo ne la propose pas.
    private func qualiteRetenue(_ a: Apercu) -> Int {
        a.qualites.first { $0 <= qualitePreferee } ?? a.qualites.last ?? 0
    }

    private func formulaire(_ a: Apercu) -> some View {
        let genreActif = genreRetenu(a)
        let qualite = qualiteRetenue(a)
        return Form {
            Section {
                HStack(alignment: .top, spacing: 12) {
                    AsyncImage(url: a.miniature.flatMap(URL.init(string:))) { $0.resizable().scaledToFill() } placeholder: { Rectangle().fill(.quaternary) }
                        .frame(width: 96, height: 72)
                        .clipShape(.rect(cornerRadius: 8))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(a.titre).font(.headline).lineLimit(3)
                        Text([a.site, a.auteur, a.duree.map(Format.duree) ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
            Section {
                if a.video && a.son {
                    Picker("Garder", selection: $genre) {
                        ForEach(Genre.allCases, id: \.self) { Text($0.nom) }
                    }
                    .pickerStyle(.segmented)
                }
                if genreActif == .video && a.qualites.count > 1 {
                    Picker("Qualité", selection: Binding { qualite } set: { qualitePreferee = $0 }) {
                        ForEach(a.qualites, id: \.self) { q in
                            Text(q >= 2160 ? "4K" : "\(q)p").tag(q)
                        }
                    }
                }
                if let taille = a.taille(genreActif, qualite) {
                    LabeledContent("Taille", value: "environ " + Format.taille(taille))
                }
            } footer: {
                if bibliotheque.existant(a, genreActif) != nil {
                    Text("Déjà dans ta bibliothèque. Tu peux la télécharger de nouveau.")
                } else if genreActif == .video && versPhotos {
                    Text("La vidéo sera ajoutée à Photos.")
                }
            }
            Section {
                Button {
                    bibliotheque.lancer(a, genreActif, qualite)
                    fermer()
                } label: {
                    Text("Télécharger").font(.headline).foregroundStyle(Color.surBraise).frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
    }
}

/// Un fichier terminé : le lire, le partager, le supprimer.
struct Detail: View {
    var element: Element
    @Environment(Bibliotheque.self) private var bibliotheque
    @Environment(LecteurAudio.self) private var lecteur
    @Environment(\.dismiss) private var fermer
    @State private var video: AVPlayer?
    @State private var envoi = false
    @State private var confirme = false

    private var actuel: Element { bibliotheque.elements.first { $0.id == element.id } ?? element }

    var body: some View {
        List {
            if element.genre == .video {
                VideoPlayer(player: video)
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .listRowInsets(EdgeInsets())
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(element.titre).font(.headline)
                    Text(element.resume).font(.subheadline).foregroundStyle(.secondary)
                }
                .textSelection(.enabled)
            }
            Section {
                if element.genre == .son {
                    Button("Écouter", systemImage: "play") { lecteur.lire(element, parmi: bibliotheque.elements.filter { $0.genre == .son }) }
                } else if actuel.dansPhotos {
                    Label("Dans Photos", systemImage: "checkmark").foregroundStyle(.secondary)
                } else {
                    Button("Enregistrer dans Photos", systemImage: "photo.badge.plus") {
                        envoi = true
                        Task {
                            await bibliotheque.envoyerVersPhotos(element)
                            envoi = false
                        }
                    }
                    .disabled(envoi)
                }
                ShareLink(item: element.url)
                if let lien = URL(string: element.lien) {
                    Link(destination: lien) { Label("Voir la publication", systemImage: "safari") }
                }
            }
            Section {
                Button("Supprimer", systemImage: "trash", role: .destructive) { confirme = true }
            }
        }
        .navigationTitle(element.genre.nom)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard element.genre == .video, video == nil else { return }
            lecteur.pause()
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            video = AVPlayer(url: element.url)
        }
        .onDisappear { video?.pause() }
        .confirmerSuppression($confirme, actuel) {
            if lecteur.element?.id == element.id { lecteur.fermer() }
            fermer()
            bibliotheque.supprimer(element)
        }
    }
}

struct Reglages: View {
    @Environment(\.dismiss) private var fermer
    @Environment(Bibliotheque.self) private var bibliotheque
    @AppStorage(Reglage.versPhotos) private var versPhotos = true
    @AppStorage(Reglage.sansCopie) private var sansCopie = false
    @State private var version = "…"
    @State private var message = ""
    @State private var recherche = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Ajouter les vidéos à Photos", isOn: $versPhotos)
                    if versPhotos { Toggle("Ne pas garder de copie ici", isOn: $sansCopie) }
                } footer: {
                    Text(versPhotos && sansCopie
                        ? "Les vidéos seront seulement dans Photos : elles prennent deux fois moins de place."
                        : "Les sons restent dans Horizon et dans Fichiers, car Photos ne les accepte pas.")
                }
                Section {
                    LabeledContent("Version", value: version)
                    Button {
                        Task { await mettreAJour() }
                    } label: {
                        HStack {
                            Text("Mettre à jour")
                            Spacer()
                            if recherche { ProgressView() }
                        }
                    }
                    .disabled(recherche)
                } header: {
                    Text("Moteur")
                } footer: {
                    Text(message.isEmpty ? "À faire si un site ne marche plus : YouTube, Instagram et TikTok changent souvent." : message)
                }
                Section {
                    Text("1. Dans Raccourcis, crée un raccourci nommé Horizon.")
                    Text("2. Dans ses détails, active « Afficher dans la feuille de partage ».")
                    Text("3. Ajoute l’action « Encoder l’URL » avec l’entrée du raccourci.")
                    Text("4. Ajoute « Ouvrir les URL », colle l’adresse ci-dessous, puis place le texte encodé juste après.")
                    Button("Copier l’adresse", systemImage: "doc.on.doc") { UIPasteboard.general.string = "horizon://telecharger?lien=" }
                } header: {
                    Text("Ouvrir depuis le menu Partager")
                }
                Section {
                    LabeledContent("Espace utilisé", value: Format.taille(bibliotheque.elements.reduce(0) { $0 + $1.taille }))
                } footer: {
                    Text("Télécharge seulement tes contenus ou ceux que tu as le droit de copier.")
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { fermer() } } }
            .task {
                do { version = try await Moteur.partage.versionActuelle() } catch {
                    version = "arrêté"
                    message = error.localizedDescription
                }
            }
        }
    }

    private func mettreAJour() async {
        recherche = true
        defer { recherche = false }
        do {
            let r = try await Moteur.partage.mettreAJour()
            message = r.nouvelle ? "Version \(r.version) prête. Ferme l’app et rouvre-la pour l’utiliser." : "Tu as déjà la dernière version."
        } catch {
            message = error.localizedDescription
        }
    }
}
