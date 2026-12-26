import SwiftUI

@main
struct HorizonApp: App {
    @State private var bibliotheque = Bibliotheque()
    @State private var lecteur = LecteurAudio()

    var body: some Scene {
        WindowGroup {
            Accueil()
                .environment(bibliotheque)
                .environment(lecteur)
                .tint(.braise)
        }
    }
}

extension Color {
    /// L'orange d'Horizon, assombri en mode clair pour rester lisible.
    static let braise = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1, green: 0.62, blue: 0.33, alpha: 1)
        : UIColor(red: 0.72, green: 0.31, blue: 0.04, alpha: 1)
    })
    /// Le texte posé sur cet orange.
    static let surBraise = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
}
