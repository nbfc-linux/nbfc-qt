#!/bin/bash

set -e

cd "$(dirname "$0")"
export DEBIAN_FRONTEND=noninteractive

osr=/etc/os-release
[ -r "$osr" ] || osr=/usr/lib/os-release
[ -r "$osr" ] || { echo "Unsupported OS"; exit 1; }
. "$osr"
case " ${ID:-} ${ID_LIKE:-} " in
  *debian*|*ubuntu*) ;;  # Mint 21: ID_LIKE=ubuntu without debian
  *) echo "Not on debian"; exit 1 ;;
esac

SRC=/tmp/nbfc-qt.src
BUILD_DIR=/tmp/nbfc-qt.build

apt update

apt install -y --no-install-recommends man-db \
  ca-certificates \
  git \
  make \
  python3

# With an argument, build that source tree instead of cloning from GitHub.
if [ $# -ge 1 ]; then
  [ -d "$1" ] || { echo "Not a directory: $1"; exit 1; }
  SRC="$1"
else
  rm -rf "$SRC"
  git clone https://github.com/nbfc-linux/nbfc-qt "$SRC"
fi

VERSION=$("$SRC/get_version.sh")

# QT_VERSION=0 builds a version that works with Qt5 and Qt6.
make -C "$SRC"

make -C "$SRC" DESTDIR="$BUILD_DIR" install

ARCH=$(dpkg --print-architecture)

DEST_DIR=/tmp/nbfc-qt.deb-stage
rm -rf "$DEST_DIR"
mkdir -p "$DEST_DIR/DEBIAN"

cp -a "$BUILD_DIR/usr" "$DEST_DIR/"

install -Dm644 "$SRC/doc/nbfc-qt.1" "$DEST_DIR/usr/share/man/man1/nbfc-qt.1"

install -Dm644 "$SRC/doc/nbfc-qt-tray.1" "$DEST_DIR/usr/share/man/man1/nbfc-qt-tray.1"

find "$DEST_DIR" -path '*/share/man/*' -type f ! -name '*.gz' -exec gzip -9 -n -f {} +

# dpkg-deb does not compute Installed-Size; fpm used int(bytes/1024).
INSTALLED_SIZE=$(find "$DEST_DIR" -type f -not -path "$DEST_DIR/DEBIAN/*" -printf '%s\n' | awk '{s+=$1} END {printf "%d\n", s/1024}')

# fix: lintian E: extended-description-is-empty -- the Description field below
# now carries a proper extended description (indented continuation lines,
# " ." paragraph break), which lintian requires per Debian Policy 3.4.
cat > "$DEST_DIR/DEBIAN/control" <<'EOF'
Package: nbfc-qt
Version: @VERSION@
Architecture: all
Depends: python3, python3-pyqt6 | python3-pyqt5, polkitd
Maintainer: Benjamin Abendroth <braph93@gmx.de>
Installed-Size: @INSTALLED_SIZE@
Section: python
Priority: optional
Homepage: https://github.com/nbfc-linux/nbfc-qt
Description: GUI for NBFC-Linux (qt-based)
 nbfc-qt is a simple Qt-based graphical user interface for nbfc-linux,
 a utility that controls the fans of notebook computers.
 .
 The package also provides nbfc-qt-tray, a system tray application for
 controlling fan speeds. Both programs support PyQt5 and PyQt6.
EOF
sed -i \
  -e "s|@VERSION@|$VERSION|g" \
  -e "s|@ARCH@|$ARCH|g" \
  -e "s|@INSTALLED_SIZE@|$INSTALLED_SIZE|g" \
  "$DEST_DIR/DEBIAN/control"

cat > "$DEST_DIR/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database /usr/share/applications || :
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache /usr/share/icons/hicolor || :
EOF
chmod 755 "$DEST_DIR/DEBIAN/postinst"

cat > "$DEST_DIR/DEBIAN/postrm" <<'EOF'
#!/bin/sh
set -e
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database /usr/share/applications || :
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache /usr/share/icons/hicolor || :
EOF
chmod 755 "$DEST_DIR/DEBIAN/postrm"

mkdir -p "$DEST_DIR/usr/share/doc/nbfc-qt"
cat > "$DEST_DIR/usr/share/doc/nbfc-qt/copyright" <<'EOF'
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: nbfc-qt
Source: https://github.com/nbfc-linux/nbfc-qt

Files: *
Copyright: 2025 Benjamin Abendroth
License: GPL-3+
EOF

BUILD_DATE=$(date +%F)
cat > "$DEST_DIR/usr/share/doc/nbfc-qt/changelog" <<EOF
nbfc-qt ($VERSION) stable; urgency=medium

  * Package built on $BUILD_DATE.

 -- Benjamin Abendroth <braph93@gmx.de>  $(date -R)
EOF
gzip -9 -n -f "$DEST_DIR/usr/share/doc/nbfc-qt/changelog"

# md5sums sorted bytewise (LC_ALL=C) like fpm/Ruby.
(cd "$DEST_DIR" && find . -type f -not -path './DEBIAN/*' -printf '%P\n' | LC_ALL=C sort | while IFS= read -r f; do md5sum "$f"; done) > "$DEST_DIR/DEBIAN/md5sums"

OUT_DIR="/root/$(basename "$0" .sh)/packages"
mkdir -p "$OUT_DIR"
PKG="$OUT_DIR/nbfc-qt_${VERSION}_${ARCH}.deb"
dpkg-deb --build --root-owner-group -Zgzip "$DEST_DIR" "$PKG"

apt install -y "$PKG"

man -w nbfc-qt >/dev/null 2>&1 || { echo "nbfc-qt.1 man page not available after install"; exit 1; }
man -w nbfc-qt-tray >/dev/null 2>&1 || { echo "nbfc-qt-tray.1 man page not available after install"; exit 1; }
