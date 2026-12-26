# Fabriquer Horizon

L'app se fabrique sous Windows, avec Ubuntu 24.04 (WSL) et [xtool](https://github.com/xtool-org/xtool). Aucun Mac n'est nécessaire.

1. Télécharge Xcode (`.xip`, version 27.3 testée) sur <https://developer.apple.com/download/all/?q=Xcode>. Laisse-le dans **Téléchargements**, sans l'ouvrir.
2. Double-clique sur **1 - Préparer le PC** : Ubuntu, Swift et xtool s'installent.
3. Fabrique l'IPA depuis le dossier du projet, dans PowerShell :

   ```powershell
   wsl -d Ubuntu-24.04 -u root -- bash iphone/outils/construire.sh ipa
   ```

`Horizon.ipa` apparaît à la racine du projet, non signé : iloader le signe au moment de l'installer.
**2 - Installer sur l'iPhone** passe directement par xtool, mais Apple refuse parfois sa connexion (erreur `-29004`).

## Dossiers

- `iphone/Sources` : l'app SwiftUI.
- `iphone/Moteur` : le moteur Python.
- `iphone/Ressources.tar.gz` : Python pour iPhone, yt-dlp, yt-dlp-ejs et certifi. `iphone/outils/preparer.py` le refait à partir de [Python-Apple-support](https://github.com/beeware/Python-Apple-support) et des paquets PyPI.
- `iphone/tests` : les tests.

## Tester

```powershell
python -m unittest discover iphone/tests
```
