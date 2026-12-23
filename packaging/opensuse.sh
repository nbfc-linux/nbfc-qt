#!/bin/sh

set -e

PROJECT=nbfc-qt
FAMILY=opensuse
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
    *opensuse*) ;;
    *) die "not an opensuse-family system; use --no-os-check" ;;
  esac
fi

BUILD_DIR="${TMPDIR:-/tmp}/${PROJECT}.${FAMILY}.build"
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

SRC="$BUILD_DIR/src"



SPEC="$BUILD_DIR/nbfc-qt.spec"
RPM_TOPDIR="$BUILD_DIR/nbfc-qt.rpm"

zypper -n --gpg-auto-import-keys install --no-recommends man \
  git \
  make \
  python3 \
  rpm-build

# Source tree: --source copies it into the build directory (the original is
# never modified); without --source the project is cloned from GitHub.
if [ -n "$SOURCE" ]; then
  [ -d "$SOURCE" ] || die "not a directory: $SOURCE"
  cp -a "$SOURCE" "$SRC"
else
  git clone "$REPO" "$SRC"
fi

VERSION=$("$SRC/get_version.sh")

cat > "$SPEC" <<'EOF'
Name:           nbfc-qt
Version:        @VERSION@
Release:        1
Summary:        GUI for NBFC-Linux (qt-based)
License:        GPL-3.0-or-later
URL:            https://github.com/nbfc-linux/nbfc-qt
Prefixes:       /
Packager:       Benjamin Abendroth <braph93@gmx.de>
BuildArch:      noarch
Requires:       python3
Requires:       python3-PyQt6
Requires:       polkit
AutoReqProv:    yes

# brp-mangle-shebangs rewrites the python3 shebang; released packages kept the env form.
%define __os_install_post %{nil}

# Match the fpm-built release packages: gzip-9 payload, MD5 file digests.
%define _binary_payload w9.gzdio
%define _binary_filedigest_algorithm 1

%description
GUI for NBFC-Linux (qt-based)

%install
cd @SRC@
make QT_VERSION=6
make DESTDIR=%{buildroot} install
install -Dm644 @SRC@/doc/nbfc-qt.1 %{buildroot}%{_mandir}/man1/nbfc-qt.1
install -Dm644 @SRC@/doc/nbfc-qt-tray.1 %{buildroot}%{_mandir}/man1/nbfc-qt-tray.1
find %{buildroot} -path '*/share/man/*' -type f ! -name '*.gz' -exec gzip -9 -f {} +
# rpmlint env-script-interpreter: use the direct interpreter path instead of /usr/bin/env
sed -i '1s|^#!/usr/bin/env python3$|#!/usr/bin/python3|' %{buildroot}/usr/bin/nbfc-qt %{buildroot}/usr/bin/nbfc-qt-tray

%files
/usr/bin/nbfc-qt
/usr/bin/nbfc-qt-tray
/usr/share/applications/nbfc-qt.desktop
/usr/share/applications/nbfc-qt-tray.desktop
/usr/share/icons/hicolor/256x256/apps/nbfc-qt.png
%{_mandir}/man1/nbfc-qt.1*
%{_mandir}/man1/nbfc-qt-tray.1*

%post
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database %{_datadir}/applications || :
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache %{_datadir}/icons/hicolor || :

%postun
command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database %{_datadir}/applications || :
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache %{_datadir}/icons/hicolor || :
EOF
sed -i \
  -e "s|@VERSION@|$VERSION|g" \
  -e "s|@SRC@|$SRC|g" \
  "$SPEC"

cat >> "$SPEC" <<EOF
%changelog
* $(LC_ALL=C date '+%a %b %d %Y') Benjamin Abendroth <braph93@gmx.de> - $VERSION-1
- Update to $VERSION
EOF

rpmbuild -bb --define "_topdir $RPM_TOPDIR" "$SPEC"

mkdir -p "$PACKAGE_DIR"
rm -f "$PACKAGE_DIR"/nbfc-qt-*.rpm
cp "$RPM_TOPDIR"/RPMS/noarch/nbfc-qt-$VERSION-1.noarch.rpm "$PACKAGE_DIR"/

# Tumbleweed image excludes docs by default; override so man pages install.
mkdir -p /etc/zypp/zypp.conf.d
printf '[main]\nrpm.install.excludedocs = false\n' > /etc/zypp/zypp.conf.d/99-nbfc-docs.conf
if [ -n "$INSTALL" ]; then
  zypper -n install --allow-unsigned-rpm "$PACKAGE_DIR"/nbfc-qt-*.rpm
fi
if [ -n "$TEST" ]; then
  man -w nbfc-qt >/dev/null 2>&1 || { echo "nbfc-qt.1 man page not available after install"; exit 1; }
  man -w nbfc-qt-tray >/dev/null 2>&1 || { echo "nbfc-qt-tray.1 man page not available after install"; exit 1; }
fi
