#!/bin/bash

DEST_DIR=/tmp/nbfc-qt.build

set -e

cd "$(dirname "$0")"

command -v apt-get >/dev/null || {
  echo "Not on a Debian family distro";
  exit 1
}

apt update

apt install -y \
  git \
  make \
  python3 \
  ruby \
  binutils

export PATH="$(ruby -r rubygems -e 'print Gem.user_dir')/bin:$PATH"

type fpm || {
  gem install --user-install fpm
}

rm -rf nbfc-qt

git clone https://github.com/nbfc-linux/nbfc-qt

cd nbfc-qt

VERSION=$(./get_version.sh)

make

make DESTDIR="$DEST_DIR" install

fpm -s dir -t deb \
  -n nbfc-qt \
  -v "$VERSION" \
  --license "GPLv3" \
  --maintainer "Benjamin Abendroth (braph93@gmx.de)" \
  --description "GUI for NBFC-Linux (qt-based)" \
  --url "https://github.com/nbfc-linux/nbfc-qt" \
  --depends "python3-pyqt6 | python3-pyqt5" \
  --prefix / \
  -C "$DEST_DIR" \
  usr

apt install -y ./nbfc-qt_*.deb
