#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if test "$#" -eq 0; then
    ./kde/build.sh
fi
exec python3 kde/packaging/install.py "$@"
