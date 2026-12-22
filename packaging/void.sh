#!/bin/sh

set -e

cd "$(dirname "$0")"

osr=/etc/os-release; [ -r "$osr" ] || osr=/usr/lib/os-release
[ -r "$osr" ] || { echo "Unsupported OS"; exit 1; }
. "$osr"
case " ${ID:-} ${ID_LIKE:-} " in
  *void*) ;;
  *) echo "Not on void"; exit 1 ;;
esac

# The official Void images contain no bash; xbps-src and all of its build
# stages need one, so install it (plus git) before anything else. xbps keeps
# every downloaded package in /var/cache/xbps; build.py mounts that directory
# as --cache-dir, so repeat builds download nothing.
xbps-install -Sy -y bash git

# With an argument, build that source tree instead of cloning from GitHub.
if [ $# -ge 1 ]; then
  [ -d "$1" ] || { echo "Not a directory: $1"; exit 1; }
  SRC="$1"
else
  rm -rf nbfc-qt
  git clone https://github.com/nbfc-linux/nbfc-qt
  SRC=nbfc-qt
fi

VERSION=$(sed -n "s/.*version='%(prog)s \([^']*\)'.*/\1/p" "$SRC/src/client/main.py" | head -1)

# xbps-src builds inside a throwaway checkout of void-packages. Stage the
# source tree there: inside the build chroot the checkout is always mounted at
# /void-packages, so the template can find the staged tree via its own path.
rm -rf void-packages
git clone --depth 1 https://github.com/void-linux/void-packages
mkdir -p void-packages/srcpkgs/nbfc-qt void-packages/local-src
cp -a "$SRC/." void-packages/local-src/
# Drop stale out-of-tree build directories from the working tree: a leftover
# CMakeCache.txt or meson-private from a host build points at host paths and
# makes the configure step inside the build chroot fail.
rm -rf void-packages/local-src/build

# The xbps template, written inplace: version is substituted below, everything
# else is fixed. do_fetch/do_extract replace the distfile machinery: the
# sources come from the staged local-src tree, not from upstream tarballs.
cat > void-packages/srcpkgs/nbfc-qt/template <<'EOF'
# Template file for 'nbfc-qt'
pkgname=nbfc-qt
version=@VERSION@
revision=1
short_desc="Qt6 frontend for nbfc-linux fan control"
maintainer="Benjamin Abendroth <braph93@gmx.de>"
license="GPL-3.0-or-later"
homepage="https://github.com/nbfc-linux/nbfc-qt"
build_style=gnu-makefile
hostmakedepends="make python3"
depends="python3 python3-pyqt6 python3-pyqt6-widgets polkit hicolor-icon-theme"
# void.sh stages the source tree (local tree or git clone) in local-src/ of
# the void-packages checkout; the template copies it into $wrksrc itself,
# so there is no distfile to fetch.
do_fetch() {
    true
}
do_extract() {
    cp -a "$XBPS_DISTDIR/local-src/." "$wrksrc/"
}
EOF
sed -i -e "s|@VERSION@|$VERSION|g" void-packages/srcpkgs/nbfc-qt/template

# xbps-src refuses to run as root unless XBPS_ALLOW_CHROOT_BREAKOUT is set;
# the build happens inside a throwaway podman container, so that is fine here.
export XBPS_ALLOW_CHROOT_BREAKOUT=yes
# -H points the xbps-src hostdir (build dependency cache repocache-<arch>,
# binpkgs) at the persistent xbps cache directory, so repeat builds that share
# the --cache-dir mount download nothing twice.
cd void-packages
./xbps-src -H /var/cache/xbps/hostdir pkg nbfc-qt

# Move the built package where build.py picks it up. Only this project's
# package: the shared cache hostdir may hold packages of other projects.
mkdir -p /root/void/packages
rm -f /root/void/packages/*.xbps
# Pin the glob to the current version: the shared cache hostdir accumulates
# packages of every version ever built here, so an unpinned glob would copy
# stale older versions alongside the new one.
cp -a /var/cache/xbps/hostdir/binpkgs/nbfc-qt-${VERSION}_*.xbps /root/void/packages/

# Prove the package is installable: xbps-install takes package names, not file
# paths, so index the built package as a local repository and install from it.
xbps-rindex -a /root/void/packages/nbfc-qt-*.xbps
xbps-install -y -R /root/void/packages nbfc-qt
nbfc-qt --version && nbfc-qt-tray --version
echo "nbfc-qt: installed OK"
