# Horizon

[English](README.en.md)

Une app iPhone pour enregistrer une vidéo ou un son à partir d'un lien public. L'iPhone fait tout lui-même : pas d'ordinateur allumé, pas de serveur, pas de compte à créer dans l'app.

- Les vidéos vont dans **Photos**.
- Les sons (M4A, ou MP3 si le site en fournit) restent dans Horizon et dans **Fichiers**.
- Le moteur est [yt-dlp](https://github.com/yt-dlp/yt-dlp), embarqué dans l'app.

iPhone avec iOS 17 ou plus récent. L'app est en français.

## Installer

Horizon n'est pas sur l'App Store. Il faut un ordinateur une première fois, puis à chaque réinstallation.

1. Télécharge `Horizon.ipa` depuis la [dernière version](https://github.com/ismollite/Horizon/releases/latest).
2. Installe [iloader](https://github.com/nab138/iloader/releases) sur l'ordinateur. Sous Windows, il faut aussi [iTunes](https://apple.co/ms).
3. Branche l'iPhone, déverrouille-le et touche **Se fier**.
4. Dans iloader, connecte ton compte Apple, choisis l'iPhone, puis importe `Horizon.ipa`.
5. Sur l'iPhone, active **Réglages > Confidentialité et sécurité > Mode développeur**, tout en bas, puis redémarre.
6. Si l'iPhone le demande : **Réglages > Général > VPN et gestion de l'appareil**, touche ton compte, puis **Faire confiance**.

Avec un compte Apple gratuit, l'app cesse de s'ouvrir au bout de 7 jours : refais l'étape 4.
iloader est un projet indépendant de Horizon. C'est à lui que tu confies ton compte Apple, jamais à Horizon.

### Avec SideStore ou AltStore

Si tu utilises déjà l'un des deux, ajoute cette source pour installer Horizon et recevoir ses mises à jour :

```
https://raw.githubusercontent.com/ismollite/Horizon/main/source.json
```

## Limites

- Contenus publics seulement : ni compte privé, ni contenu protégé (DRM).
- Garde Horizon ouvert pendant un long téléchargement : iOS met vite en pause les apps quittées.
- Les photos, et les éléments d'un carrousel après le premier, ne sont pas téléchargés.
- Dailymotion, et d'autres sites qui diffusent de la même façon, ne marchent pas encore pour la vidéo.
- Un site peut changer et bloquer les téléchargements jusqu'à la prochaine mise à jour du moteur.

## Vie privée

Horizon n'a ni serveur, ni publicité, ni mesure d'audience. L'app contacte les sites des liens que tu lui donnes, et `pypi.org` pour mettre à jour son moteur.

## Usage responsable

Enregistre seulement tes propres contenus, ou ceux que tu as le droit de copier. Les conditions d'utilisation de nombreux sites interdisent le téléchargement ; tu es responsable de l'usage que tu fais de l'app.

Horizon n'est affilié à aucun des sites pris en charge, ni à Apple.

## Développer

Voir [docs/fabriquer.md](docs/fabriquer.md).

## Licence

Code de Horizon : [MIT](LICENSE). Composants embarqués : [LICENCES-TIERS.md](LICENCES-TIERS.md).
