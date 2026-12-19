#!/bin/bash

set -e

# No cd into the script dir: it lives under /root, which the build user
# "nobody" cannot traverse, and git refuses to run with an inaccessible cwd.

osr=/etc/os-release
[ -r "$osr" ] || osr=/usr/lib/os-release
[ -r "$osr" ] || { echo "Unsupported OS"; exit 1; }
. "$osr"
case " ${ID:-} ${ID_LIKE:-} " in
  *arch*) ;;
  *) echo "Not on arch"; exit 1 ;;
esac

pacman -Sy

pacman -S --noconfirm --needed \
  git \
  base-devel \
  python3

rm -rf /tmp/nbfc-qt
runuser -u nobody -- git clone https://github.com/nbfc-linux/nbfc-qt /tmp/nbfc-qt

cd /tmp/nbfc-qt/pkgbuilds/nbfc-qt-git

runuser -u nobody -- makepkg -d

PKG=$(ls | grep pkg.tar.zst | grep -v debug)

OUT_DIR="/root/$(basename "$0" .sh)/packages"
mkdir -p "$OUT_DIR"

cp "$PKG" "$OUT_DIR"/

pacman -U --noconfirm "$OUT_DIR/$PKG"