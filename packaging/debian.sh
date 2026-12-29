#!/bin/sh

set -e

PROJECT=nbfc-qt
FAMILY=debian
REPO=https://github.com/nbfc-linux/nbfc-qt

die() {
  echo "$0: $1" >&2
  exit 1
}

usage() {
  cat <<EOF
Usage: $0 [OPTION]...

Builds the $PROJECT package for the $FAMILY family.

Options:
  --source <DIR>       Build the source tree in <DIR> instead of cloning
                       $REPO. The tree is copied into the build directory;
                       the original is never modified.
  --package-dir <DIR>  Copy the built package to <DIR>
                       (default: current working directory).
  --no-os-check        Build even when the OS is not of the $FAMILY family.
  --install            Install the built package after building.
  --test               Test the installed package (requires --install).
  --help               Show this help and exit.
EOF
}

SOURCE=
PACKAGE_DIR=$(pwd)
OS_CHECK=yes
INSTALL=
TEST=

while [ $# -gt 0 ]; do
  case "$1" in
    --help)
      usage
      exit 0
      ;;
    --source=*)
      SOURCE=${1#--source=}
      ;;
    --source)
      [ $# -ge 2 ] || die "--source needs a value"
      SOURCE=$2
      shift
      ;;
    --package-dir=*)
      PACKAGE_DIR=${1#--package-dir=}
      ;;
    --package-dir)
      [ $# -ge 2 ] || die "--package-dir needs a value"
      PACKAGE_DIR=$2
      shift
      ;;
    --no-os-check)
      OS_CHECK=no
      ;;
    --install)
      INSTALL=yes
      ;;
    --test)
      TEST=yes
      ;;
    *)
      die "unknown option: $1 (see --help)"
      ;;
  esac
  shift
done

if [ -n "$TEST" ] && [ -z "$INSTALL" ]; then
  die "--test requires --install"
fi

if [ "$(id -u)" -ne 0 ]; then
  die "must run as root"
fi

if [ "$OS_CHECK" = yes ]; then
  osr=/etc/os-release
  [ -r "$osr" ] || osr=/usr/lib/os-release
  [ -r "$osr" ] || die "cannot read os-release; use --no-os-check"
  . "$osr"
  case " ${ID:-} ${ID_LIKE:-} " in
    *debian*|*ubuntu*) ;;  # Mint 21: ID_LIKE=ubuntu without debian
    *) die "not a debian-family system; use --no-os-check" ;;
  esac
fi

BUILD_DIR="${TMPDIR:-/tmp}/${PROJECT}.${FAMILY}.build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

SRC="$BUILD_DIR/src"

export DEBIAN_FRONTEND=noninteractive


BUILD_DIR="$BUILD_DIR/nbfc-qt.build"

apt update

apt install -y --no-install-recommends man-db \
  ca-certificates \
  git \
  make \
  python3

# Source tree: --source copies it into the build directory (the original is
# never modified); without --source the project is cloned from GitHub.
if [ -n "$SOURCE" ]; then
  [ -d "$SOURCE" ] || die "not a directory: $SOURCE"
  cp -a "$SOURCE" "$SRC"
else
  git clone "$REPO" "$SRC"
fi

VERSION=$("$SRC/get_version.sh")

# QT_VERSION=0 builds a version that works with Qt5 and Qt6.
make -C "$SRC"

make -C "$SRC" DESTDIR="$BUILD_DIR" install

ARCH=$(dpkg --print-architecture)

DEST_DIR="$BUILD_DIR/nbfc-qt.deb-stage"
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
# pkexec is a separate package since the polkit split (Debian bookworm+,
# Ubuntu jammy+); polkitd alone does not pull it in, but root_worker.py
# invokes `pkexec` for privileged operations. See round-2 test findings.
cat > "$DEST_DIR/DEBIAN/control" <<'EOF'
Package: nbfc-qt
Version: @VERSION@
Architecture: all
Depends: python3, python3-pyqt6 | python3-pyqt5, polkitd, pkexec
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

mkdir -p "$PACKAGE_DIR"
rm -f "$PACKAGE_DIR"/nbfc-qt_*.deb
PKG="$PACKAGE_DIR/nbfc-qt_${VERSION}_${ARCH}.deb"
dpkg-deb --build --root-owner-group -Zgzip "$DEST_DIR" "$PKG"

if [ -n "$INSTALL" ]; then
  apt install -y "$PKG"
fi

if [ -n "$TEST" ]; then
  man -w nbfc-qt >/dev/null 2>&1 || { echo "nbfc-qt.1 man page not available after install"; exit 1; }
  man -w nbfc-qt-tray >/dev/null 2>&1 || { echo "nbfc-qt-tray.1 man page not available after install"; exit 1; }
fi
