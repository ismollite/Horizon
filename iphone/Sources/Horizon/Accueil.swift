import SwiftUI
import UniformTypeIdentifiers

private struct Demande: Identifiable {
    let id = UUID()
    var texte: String
}

private enum Filtre: String, CaseIterable {
    case tout = "Tout", videos = "Vidéos", sons = "Sons"

    func garde(_ e: Element) -> Bool {
        switch self {
        case .tout: true
        case .videos: e.genre == .video
        case .sons: e.genre == .son
        }
    }
}

struct Accueil: View {
    @Environment(Bibliotheque.self) private var bibliotheque
    @Environment(LecteurAudio.self) private var lecteur
    @State private var lien = ""
    @State private var demande: Demande?
    @State private var filtre = Filtre.tout
    @State private var recherche = ""
    @State private var reglages = false
    @State private var chemin: [Element] = []

    private var visibles: [Element] {
        bibliotheque.elements.filter {
            filtre.garde($0) && (recherche.isEmpty || $0.titre.localizedStandardContains(recherche) || $0.auteur.localizedStandardContains(recherche))
        }
    }

    var body: some View {
        @Bindable var bibliotheque = bibliotheque
        NavigationStack(path: $chemin) {
            List {
                if recherche.isEmpty {
                    saisie
                    if !bibliotheque.travaux.isEmpty {
                        Section("En cours") {
                            ForEach(bibliotheque.travaux) { LigneTravail(travail: $0) }
                        }
                    }
                }
                contenu
            }
            .navigationTitle("Horizon")
            .searchable(text: $recherche, prompt: "Titre ou auteur")
            .toolbar {
                Button("Réglages", systemImage: "gearshape") { reglages = true }
            }
            .navigationDestination(for: Element.self) { Detail(element: $0) }
            .safeAreaInset(edge: .bottom) {
                if lecteur.element != nil { MiniLecteur() }
            }
        }
        .sheet(item: $demande) { FicheApercu(texte: $0.texte) }
        .sheet(isPresented: $reglages) { Reglages() }
        .onOpenURL(perform: recevoir)
        .alert("Photos", isPresented: Binding { bibliotheque.annonce != nil } set: { if !$0 { bibliotheque.annonce = nil } }) {
            Button("OK") {}
        } message: {
            Text(bibliotheque.annonce ?? "")
        }
        // démarre le moteur pendant que l'utilisateur colle son lien
        .task { _ = try? await Moteur.partage.versionActuelle() }
    }

    private var saisie: some View {
        Section {
            HStack {
                TextField("Lien à télécharger", text: $lien)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { ouvrir(lien) }
                    .frame(minHeight: 44)
                if lien.isEmpty {
                    PasteButton(supportedContentTypes: [.url, .plainText], payloadAction: coller)
                        .labelStyle(.titleAndIcon)
                        .buttonBorderShape(.capsule)
                } else {
                    Button("Effacer", systemImage: "xmark.circle.fill") { lien = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .buttonStyle(.borderless)
        } footer: {
            Text("YouTube, Instagram, TikTok, Facebook, X, SoundCloud et bien d’autres.")
        }
    }

    @ViewBuilder private var contenu: some View {
        if bibliotheque.elements.isEmpty {
            if bibliotheque.travaux.isEmpty {
                ContentUnavailableView("Rien pour l’instant", systemImage: "arrow.down.circle",
                                       description: Text("Copie le lien d’une publication, puis touche Coller."))
                    .listRowBackground(Color.clear)
            }
        } else {
            Section {
                if visibles.isEmpty {
                    Text(recherche.isEmpty ? "Aucun fichier de ce type." : "Aucun résultat pour « \(recherche) ».")
                        .foregroundStyle(.secondary)
                }
                ForEach(visibles) { LigneElement(element: $0, sons: visibles.filter { $0.genre == .son }, chemin: $chemin) }
            } header: {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Bibliothèque")
                    Picker("Afficher", selection: $filtre) {
                        ForEach(Filtre.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }
                .textCase(nil)
                .padding(.bottom, 8)
            }
        }
    }

    private func ouvrir(_ texte: String) {
        guard !texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        demande = Demande(texte: texte)
        lien = ""
    }

    private func coller(_ objets: [NSItemProvider]) {
        guard let objet = objets.first else { return }
        if objet.canLoadObject(ofClass: URL.self) {
            _ = objet.loadObject(ofClass: URL.self) { url, _ in
                if let url { Task { @MainActor in ouvrir(url.absoluteString) } }
            }
        } else {
            _ = objet.loadObject(ofClass: String.self) { texte, _ in
                if let texte { Task { @MainActor in ouvrir(texte) } }
            }
        }
    }

    /// horizon://telecharger?lien=… : montre l'aperçu, sans jamais télécharger seul.
    private func recevoir(_ url: URL) {
        guard url.scheme == "horizon", let texte = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "lien" })?.value else { return }
        reglages = false
        demande = nil
        // laisse la fiche déjà ouverte se fermer
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            ouvrir(texte)
        }
    }
}

// MARK: - Lignes

struct Vignette: View {
    var fichier: URL?
    var genre: Genre

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let fichier, let image = UIImage(contentsOfFile: fichier.path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: genre == .video ? "film" : "waveform").foregroundStyle(.secondary)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(.rect(cornerRadius: 8))
        .accessibilityHidden(true)
    }
}

private struct LigneTravail: View {
    @Environment(Bibliotheque.self) private var bibliotheque
    var travail: Travail

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(travail.apercu.titre).font(.headline).lineLimit(2)
                etat
            }
            Spacer(minLength: 0)
            if travail.echoue {
                bouton("Réessayer", "arrow.clockwise") { bibliotheque.reessayer(travail) }
            }
            bouton(travail.echoue ? "Retirer" : "Annuler", "xmark") { bibliotheque.retirer(travail) }
        }
        .buttonStyle(.borderless)
    }

    @ViewBuilder private var etat: some View {
        switch travail.etat {
        case .attente:
            Text("En attente").font(.subheadline).foregroundStyle(.secondary)
        case .encours(let part):
            if let part { ProgressView(value: part) } else { ProgressView().progressViewStyle(.linear) }
            Text(travail.detail.isEmpty ? "Connexion au site" : travail.detail)
                .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
        case .finition:
            ProgressView(value: 1)
            Text("Préparation du fichier").font(.subheadline).foregroundStyle(.secondary)
        case .echec(let message):
            Text(message).font(.subheadline).foregroundStyle(.red)
        }
    }

    private func bouton(_ nom: String, _ icone: String, _ action: @escaping () -> Void) -> some View {
        Button(nom, systemImage: icone, action: action)
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
    }
}

private struct LigneElement: View {
    @Environment(Bibliotheque.self) private var bibliotheque
    @Environment(LecteurAudio.self) private var lecteur
    var element: Element
    var sons: [Element]
    @Binding var chemin: [Element]
    @State private var confirme = false

    private var enLecture: Bool { lecteur.element?.id == element.id }

    var body: some View {
        Button {
            if element.genre == .video { chemin.append(element) }
            else if enLecture { lecteur.basculer() }
            else { lecteur.lire(element, parmi: sons) }
        } label: {
            HStack(spacing: 12) {
                Vignette(fichier: element.miniature, genre: element.genre)
                VStack(alignment: .leading, spacing: 3) {
                    Text(element.titre).font(.headline).lineLimit(2)
                        .foregroundStyle(enLecture ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    Text(element.resume).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if element.dansPhotos {
                    Image(systemName: "photo.badge.checkmark").foregroundStyle(.secondary).accessibilityLabel("Dans Photos")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Détails", systemImage: "info.circle") { chemin.append(element) }
            ShareLink(item: element.url)
            Button("Supprimer", systemImage: "trash", role: .destructive) { confirme = true }
        }
        .swipeActions(allowsFullSwipe: false) {
            Button("Supprimer", systemImage: "trash") { confirme = true }.tint(.red)
        }
        .confirmerSuppression($confirme, element) {
            if enLecture { lecteur.fermer() }
            bibliotheque.supprimer(element)
        }
    }
}

extension View {
    func confirmerSuppression(_ montre: Binding<Bool>, _ element: Element, _ action: @escaping () -> Void) -> some View {
        confirmationDialog("Supprimer « \(element.titre) » ?", isPresented: montre, titleVisibility: .visible) {
            Button("Supprimer d’Horizon", role: .destructive, action: action)
        } message: {
            Text(element.dansPhotos ? "La vidéo restera dans Photos." : "Le fichier sera effacé définitivement.")
        }
    }
}

// MARK: - Mini-lecteur

private struct MiniLecteur: View {
    @Environment(LecteurAudio.self) private var lecteur
    @State private var glisse: Double?

    var body: some View {
        if let element = lecteur.element {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(element.titre).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text("\(Format.duree(glisse ?? lecteur.position)) sur \(Format.duree(lecteur.duree))")
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    bouton(lecteur.joue ? "Pause" : "Lire", lecteur.joue ? "pause.fill" : "play.fill") { lecteur.basculer() }
                    bouton("Fermer le lecteur", "xmark") { lecteur.fermer() }
                }
                Slider(value: Binding { min(glisse ?? lecteur.position, max(lecteur.duree, 1)) } set: { glisse = $0 }, in: 0...max(lecteur.duree, 1), onEditingChanged: { enCours in
                    if !enCours, let cible = glisse {
                        lecteur.aller(a: cible)
                        glisse = nil
                    }
                })
                .accessibilityLabel("Position")
                .accessibilityValue(Format.duree(lecteur.position))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private func bouton(_ nom: String, _ icone: String, _ action: @escaping () -> Void) -> some View {
        Button(nom, systemImage: icone, action: action)
            .labelStyle(.iconOnly)
            .font(.title3)
            .contentTransition(.symbolEffect(.replace))
            .frame(minWidth: 44, minHeight: 44)
    }
}
