#!/bin/sh

set -e

cd "$(dirname "$0")"

osr=/etc/os-release; [ -r "$osr" ] || osr=/usr/lib/os-release
[ -r "$osr" ] || { echo "Unsupported OS"; exit 1; }
. "$osr"
case " ${ID:-} ${ID_LIKE:-} " in
  *alpine*) ;;
  *) echo "Not on alpine"; exit 1 ;;
esac

# The frontend is Python + Qt6; the Makefile bundles the sources into single
# executable python scripts. py3-qt6 provides the PyQt6 bindings (the build
# uses QT_VERSION=0, i.e. Qt5 and Qt6 support, but only Qt6 is available on
# Alpine, so the Qt6 code path is what runs).
DEPENDS="python3 py3-qt6 polkit hicolor-icon-theme"
MAKEDEPS="python3"
apk add abuild build-base git $MAKEDEPS $DEPENDS

# With an argument, build that source tree instead of cloning from GitHub.
if [ $# -ge 1 ]; then
  [ -d "$1" ] || { echo "Not a directory: $1"; exit 1; }
  SRC="$1"
else
  rm -rf nbfc-qt
  git clone https://github.com/nbfc-linux/nbfc-qt
  SRC=nbfc-qt
fi

# busybox sed's BRE only captures correctly when the capture group is
# followed by .* in the pattern (a pattern ending in a literal quote
# captures to end of line, trailing comma included).
VERSION=$(sed -n "s/.*version='%(prog)s \([^']*\).*/\1/p" "$SRC/src/client/main.py" | head -1)

# abuild builds in place: APKBUILD, source tarball and the generated src/pkg
# trees all live in the working directory. Stage the source tree as a tarball
# named like an upstream release, so the APKBUILD's source/sha512sums
# machinery works unchanged.
rm -rf apkbuild
mkdir -p "apkbuild/work/nbfc-qt-$VERSION"
cp -a "$SRC/." "apkbuild/work/nbfc-qt-$VERSION/"
tar -C apkbuild/work -czf "apkbuild/nbfc-qt-$VERSION.tar.gz" "nbfc-qt-$VERSION"
SHA512=$(sha512sum "apkbuild/nbfc-qt-$VERSION.tar.gz" | cut -d' ' -f1)
cd apkbuild

# The APKBUILD, written inplace: version, arch, deps and checksum are
# substituted below, everything else is fixed.
cat > APKBUILD <<'EOF'
pkgname=nbfc-qt
pkgver=@VERSION@
pkgrel=0
pkgdesc="Qt6 frontend for nbfc-linux fan control"
maintainer="Benjamin Abendroth <braph93@gmx.de>"
url="https://github.com/nbfc-linux/nbfc-qt"
arch="@ARCH@"
license="GPL-3.0-or-later"
depends="@DEPENDS@"
makedepends="@MAKEDEPS@"
options="!check"
source="$pkgname-$pkgver.tar.gz"
sha512sums="@SHA512@  $pkgname-$pkgver.tar.gz"

prepare() {
  cd "$builddir"
  # Nothing to generate: the Makefile bundles the python sources itself.
  true
}

build() {
  cd "$builddir"
  # The default target bundles src/*.py into the nbfc-qt.py and
  # nbfc-qt-tray.py executables (src/ico.py is generated from fan.ico
  # with base64, which busybox provides).
  make
}

package() {
  cd "$builddir"
  make DESTDIR="$pkgdir" install
}
EOF
sed -i -e "s|@VERSION@|$VERSION|g" -e "s|@ARCH@|$(uname -m)|g" \
  -e "s|@DEPENDS@|$DEPENDS|g" -e "s|@MAKEDEPS@|$MAKEDEPS|g" \
  -e "s|@SHA512@|$SHA512|g" APKBUILD

# abuild refuses to run as root without -F; the build happens inside a
# throwaway podman container, so that is fine here. The generated signing key
# must be trusted system-wide, or abuild's own repository index step fails
# with "UNTRUSTED signature".
abuild-keygen -a -n
cp /root/.config/abuild/*.rsa.pub /etc/apk/keys/
abuild -F

# Move the built package where build.py picks it up. abuild writes it under
# REPODEST (/root/.local/share/abuild/<repo>/<arch>/ by default).
mkdir -p /root/alpine/packages
rm -f /root/alpine/packages/*.apk
find /root/.local/share/abuild -name "nbfc-qt-$VERSION-r0.apk" -exec cp -a {} /root/alpine/packages/ \;

# Prove the package is installable: apk installs a local .apk file with
# --allow-untrusted (the signing key is not in the target's trust store).
apk add --allow-untrusted /root/alpine/packages/nbfc-qt-*.apk
nbfc-qt --version && nbfc-qt-tray --version
echo "nbfc-qt: installed OK"