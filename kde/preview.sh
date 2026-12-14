#!/bin/sh
set -eu
vault=""
if [ "$#" -gt 0 ] && [ "${1#--}" = "$1" ]; then
    vault=$(realpath -s -- "$1")
    shift
fi
for option in "$@"; do
    case "$option" in
        --3d|--glide|--still|--no-labels) ;;
        *) echo "Usage: kde/preview.sh [vault] [--3d] [--glide|--still] [--no-labels]" >&2; exit 2 ;;
    esac
done
cd "$(dirname "$0")/.."
kde/build.sh
exec "$(pkg-config --variable=bindir Qt6Core)/qml" target/kde/Preview.qml -- "$@" "$vault"
