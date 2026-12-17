#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Run after flutter build linux --release on Arch Linux x86_64.
set -euo pipefail
cd "$(dirname "$0")/.."
tools="$(realpath "${1:?Pass the directory containing appimagetool and the type 2 runtime}")"
(
  cd "$tools"
  sha256sum -c - <<'HASHES'
e8c1169c4af66c3184d7ee110713d4be04befe671fa358e2c1591ee840553b03  appimagetool-x86_64.AppImage
617aa77314d57c8b8e4fae9c3f0b35af7b30d5529cb69e98f64f92510ed98a46  runtime-x86_64
HASHES
)
version="$(sed -n 's/^version: \([0-9.]*\)+.*/\1/p' pubspec.yaml)"
bundle="$PWD/build/linux/x64/release/bundle"
test -n "$version" && test -x "$bundle/lounge_talk" || exit 1
out="$PWD/build/LoungeTalk-$version-Linux-x86_64.AppImage"
tmp="$(mktemp -d "$PWD/build/package-XXXXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT
root="$tmp/LoungeTalk.AppDir"
id=org.loungetalk.lounge_talk
payload="$root/usr/lib/loungetalk"
licenses="$root/usr/share/licenses/LoungeTalk"
mkdir -p "$root"/usr/{bin,lib,share/{applications,icons/hicolor/256x256/apps}} "$licenses"
cp -a "$bundle" "$payload"
ln -s ../lib/loungetalk/lounge_talk "$root/usr/bin/lounge_talk"
for lib in libayatana-appindicator3.so.1 libdbusmenu-gtk3.so.4 libdbusmenu-glib.so.4; do
  cp -L "/usr/lib/$lib" "$payload/lib/$lib"
done
cp LICENSE /usr/share/licenses/spdx/{GPL-3.0-only,LGPL-2.1-only}.txt "$licenses/"
cat > "$licenses/Components.txt" <<'TXT'
LoungeTalk (AGPL-3.0-only)
Flutter, plugin, font and audio notices are available under Settings > Licenses.
Linux tray libraries from Arch Linux
libayatana-appindicator (GPL-3.0-only)
https://github.com/AyatanaIndicators/libayatana-appindicator
https://gitlab.archlinux.org/archlinux/packaging/packages/libayatana-appindicator
libdbusmenu-glib and libdbusmenu-gtk3 (LGPL-2.1-only OR LGPL-3.0-only)
https://launchpad.net/libdbusmenu
https://gitlab.archlinux.org/archlinux/packaging/packages/libdbusmenu
AppImage type 2 runtime
https://github.com/AppImage/type2-runtime
TXT
pacman -Q libayatana-appindicator libdbusmenu-glib libdbusmenu-gtk3 >> "$licenses/Components.txt"
cat > "$root/AppRun" <<'SH'
#!/bin/sh
set -eu
base="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
export XDG_DATA_DIRS="$base/usr/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
export LD_LIBRARY_PATH="$base/usr/lib/loungetalk/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$base/usr/lib/loungetalk/lounge_talk" "$@"
SH
chmod 755 "$root/AppRun"
cat > "$root/$id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=LoungeTalk
GenericName=Group voice chat
GenericName[pt_BR]=Conversa em grupo por voz
Comment=Host or join a private voice lounge
Comment[pt_BR]=Crie uma sala de voz privada ou entre com um convite
Exec=lounge_talk
Icon=$id
Terminal=false
Categories=Network;Chat;
StartupWMClass=Org.loungetalk.lounge_talk
X-AppImage-Version=$version
DESKTOP
desktop-file-validate "$root/$id.desktop"
ln -s "../../../$id.desktop" "$root/usr/share/applications/$id.desktop"
rsvg-convert --width 256 --height 256 assets/mark.svg -o "$root/$id.png"
cp "$root/$id.png" "$root/usr/share/icons/hicolor/256x256/apps/"
cd "$tmp"
ARCH=x86_64 VERSION="$version" "$tools/appimagetool-x86_64.AppImage" --appimage-extract-and-run \
  --runtime-file "$tools/runtime-x86_64" --no-appstream "$root" "$tmp/package.AppImage"
chmod 755 package.AppImage
./package.AppImage --appimage-extract > /dev/null
diff --no-dereference --recursive --brief "$root" squashfs-root
test -x squashfs-root/usr/bin/lounge_talk
mv package.AppImage "$out"
sha256sum "$out"
