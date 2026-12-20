#!/bin/bash

set -e

cd "$(dirname "$0")"

osr=/etc/os-release
[ -r "$osr" ] || osr=/usr/lib/os-release
[ -r "$osr" ] || { echo "Unsupported OS"; exit 1; }
. "$osr"
case " ${ID:-} ${ID_LIKE:-} " in
  *opensuse*) ;;
  *) echo "Not on opensuse"; exit 1 ;;
esac

SRC=/tmp/nbfc-qt.src
SPEC=/tmp/nbfc-qt.spec
RPM_TOPDIR=/tmp/nbfc-qt.rpm

zypper -n --gpg-auto-import-keys install --no-recommends man \
  git \
  make \
  python3 \
  rpm-build

# With an argument, build that source tree instead of cloning from GitHub.
if [ $# -ge 1 ]; then
  [ -d "$1" ] || { echo "Not a directory: $1"; exit 1; }
  SRC="$1"
else
  rm -rf "$SRC"
  git clone https://github.com/nbfc-linux/nbfc-qt "$SRC"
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

OUT_DIR="/root/$(basename "$0" .sh)/packages"
mkdir -p "$OUT_DIR"
cp "$RPM_TOPDIR"/RPMS/*/*.rpm "$OUT_DIR"/

# Tumbleweed image excludes docs by default; override so man pages install.
mkdir -p /etc/zypp/zypp.conf.d
printf '[main]\nrpm.install.excludedocs = false\n' > /etc/zypp/zypp.conf.d/99-nbfc-docs.conf
zypper -n install --allow-unsigned-rpm "$OUT_DIR"/nbfc-qt-*.rpm

man -w nbfc-qt >/dev/null 2>&1 || { echo "nbfc-qt.1 man page not available after install"; exit 1; }
man -w nbfc-qt-tray >/dev/null 2>&1 || { echo "nbfc-qt-tray.1 man page not available after install"; exit 1; }
