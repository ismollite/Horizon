#!/bin/bash
# construire.sh [fabriquer|ipa|installer] : fabrique l'app, puis en fait un IPA ou l'installe sur l'iPhone branché.
set -euo pipefail
export PATH=/opt/swift/usr/bin:$PATH
# l'iPhone est relié à Windows : on passe par iTunes
export USBMUXD_SOCKET_ADDRESS=127.0.0.1:27015
projet=$(cd "$(dirname "$0")/.." && pwd)
travail=~/horizon
mode=${1:-installer}

mkdir -p "$travail"
for d in Sources Reglages Package.swift xtool.yml; do rm -rf "${travail:?}/$d"; cp -r "$projet/$d" "$travail/"; done
if [ ! -d "$travail/Ressources" ] || [ "$projet/Ressources.tar.gz" -nt "$travail/.ressources" ]; then
  rm -rf "$travail/Ressources"; tar -xzf "$projet/Ressources.tar.gz" -C "$travail"; touch "$travail/.ressources"
fi
cp "$projet/Moteur/horizon_moteur.py" "$travail/Ressources/python/app/"
rm -f "$travail"/Ressources/python/app/__pycache__/horizon_moteur.*   # la version compilée ne doit pas masquer la nouvelle
cd "$travail"

if ! swift sdk list 2>/dev/null | grep -q darwin; then
  xip=$(ls -t /mnt/c/Users/*/Downloads/Xcode*.xip 2>/dev/null | head -1 || true)
  [ -n "$xip" ] || { echo "Il manque Xcode : télécharge le fichier Xcode .xip dans Téléchargements, puis relance."; exit 2; }
  echo "== Préparation du SDK iPhone depuis $(basename "$xip") (long)"
  xtool sdk install "$xip"
fi
echo "== Fabrication"
xtool dev build
app=xtool/Horizon.app
for f in Horizon Info.plist python/lib/python3.14/os.py python/paquets/yt_dlp/version.py Frameworks/Python.framework/Python Frameworks/_ssl.framework/_ssl; do
  [ -e "$app/$f" ] || { echo "App incomplète : $f"; exit 3; }
done
echo "App fabriquée : $(du -sh "$app" | cut -f1)"
if [ "$mode" = ipa ]; then
  xtool dev build --ipa
  cp xtool/Horizon.ipa "${SORTIE:-$projet/..}/Horizon.ipa"
  echo "Horizon.ipa est prêt."
fi
[ "$mode" = installer ] || exit 0

if ! xtool auth status 2>/dev/null | grep -qi 'logged in'; then
  echo "== Connexion à Apple : choisis 1 (Password) avec un compte gratuit, 0 (API Key) avec un compte développeur."
  xtool auth login
fi
echo "== Branche l'iPhone en USB, déverrouille-le et touche « Se fier »."
xtool dev run
