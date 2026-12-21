#!/usr/bin/env python3

import sys
import requests

OWNER = "nbfc-linux"
REPO  = "nbfc-qt"
URL   = f"https://api.github.com/repos/{OWNER}/{REPO}/releases/latest"

with open(sys.argv[1]) as fh:
    content = fh.read()

response = requests.get(URL)
if response.status_code == 404:
    sys.exit("error: no GitHub release found for %s/%s yet; "
             "the README generator needs at least one release." % (OWNER, REPO))
response.raise_for_status()
releases = response.json()

DEBIAN = None
FEDORA = None
ARCHLINUX = None
VOID = None
ALPINE = None
OPENSUSE = None

TAG = releases['tag_name']

for release in releases['assets']:
    name = release['name']
    url  = release['browser_download_url']

    if name.endswith('.deb'):
        DEBIAN = (name, url)

    elif name.startswith('fedora-'):
        FEDORA = (name, url)

    elif name.startswith('opensuse-'):
        OPENSUSE = (name, url)

    elif name.endswith('pkg.tar.zst'):
        ARCHLINUX = (name, url)

    elif name.startswith('void-'):
        VOID = (name, url)

    elif name.startswith('alpine-'):
        ALPINE = (name, url)

content = content.replace('%TAG%', TAG)
content = content.replace('%ARCHLINUX_PACKAGE%', ARCHLINUX[0])
content = content.replace('%ARCHLINUX_URL%',     ARCHLINUX[1])
content = content.replace('%DEBIAN_PACKAGE%',    DEBIAN[0])
content = content.replace('%DEBIAN_URL%',        DEBIAN[1])
content = content.replace('%FEDORA_PACKAGE%',    FEDORA[0])
content = content.replace('%FEDORA_URL%',        FEDORA[1])
content = content.replace('%OPENSUSE_PACKAGE%',  OPENSUSE[0])
content = content.replace('%OPENSUSE_URL%',      OPENSUSE[1])
content = content.replace('%VOID_PACKAGE%',      VOID[0])
content = content.replace('%VOID_URL%',          VOID[1])
content = content.replace('%ALPINE_PACKAGE%',    ALPINE[0])
content = content.replace('%ALPINE_URL%',        ALPINE[1])

print(content)
