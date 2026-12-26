#!/bin/bash
# Prépare Ubuntu pour fabriquer l'app : Swift, usbmuxd et xtool. Peut être relancé sans risque.
set -euo pipefail
SWIFT=6.4.4
XTOOL=1.26.0
XTOOL_SHA=1db531d39dcc96e18d7365b990f4803b896b20bbb5c2b4c9aac4da860460f26d
export DEBIAN_FRONTEND=noninteractive
. /etc/os-release
[ "$VERSION_ID" = 24.04 ] && [ "$(uname -m)" = x86_64 ] || { echo "Ubuntu 24.04 (x86_64) est attendu."; exit 1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

echo "== 1/3 Outils d'Ubuntu"
apt-get update -q
apt-get install -yq binutils ca-certificates curl git gnupg2 libc6-dev libcurl4-openssl-dev libedit2 libgcc-13-dev \
  libncurses-dev libpython3-dev libsqlite3-0 libstdc++-13-dev libxml2-dev libz3-dev pkg-config tzdata unzip zip zlib1g-dev \
  usbmuxd libimobiledevice-utils

echo "== 2/3 Swift $SWIFT (environ 1,1 Go)"
if ! /opt/swift/usr/bin/swift --version 2>/dev/null | grep -q "$SWIFT"; then
  url=https://download.swift.org/swift-$SWIFT-release/ubuntu2404/swift-$SWIFT-RELEASE/swift-$SWIFT-RELEASE-ubuntu24.04.tar.gz
  curl -fL --retry 3 --progress-bar -o "$tmp/swift.tgz" "$url"
  curl -fsSL -o "$tmp/swift.sig" "$url.sig"
  export GNUPGHOME="$tmp/cles"; mkdir -m 700 "$GNUPGHOME"
  curl -fsSL https://www.swift.org/keys/all-keys.asc | gpg -q --import
  gpg -q --verify "$tmp/swift.sig" "$tmp/swift.tgz"   # s'arrête ici si le fichier n'est pas celui de Swift
  rm -rf /opt/swift.neuf && mkdir /opt/swift.neuf
  tar -xzf "$tmp/swift.tgz" -C /opt/swift.neuf --strip-components=1
  rm -rf /opt/swift && mv /opt/swift.neuf /opt/swift
fi
echo 'export PATH=/opt/swift/usr/bin:$PATH' > /etc/profile.d/swift.sh

echo "== 3/3 xtool $XTOOL"
if [ ! -e "/opt/xtool-$XTOOL/AppRun" ]; then
  curl -fL --retry 3 --progress-bar -o "$tmp/xtool" "https://github.com/xtool-org/xtool/releases/download/$XTOOL/xtool-x86_64.AppImage"
  echo "$XTOOL_SHA  $tmp/xtool" | sha256sum -c -
  chmod +x "$tmp/xtool"
  (cd "$tmp" && ./xtool --appimage-extract >/dev/null)
  mv "$tmp/squashfs-root" "/opt/xtool-$XTOOL"
  chmod -R a+rX "/opt/xtool-$XTOOL"
fi
printf '#!/bin/sh\nexec /opt/xtool-%s/AppRun "$@"\n' "$XTOOL" > /usr/local/bin/xtool
chmod +x /usr/local/bin/xtool

PATH=/opt/swift/usr/bin:$PATH
swift --version 2>&1 | head -1
xtool --help | head -1
echo "== Tout est prêt."
