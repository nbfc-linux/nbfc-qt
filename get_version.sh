#!/bin/sh
# Print the project version; source of truth is the --version string in src/client/main.py
grep -oP "(?<=version='%\(prog\)s )[^']+" "$(dirname "$0")/src/client/main.py"