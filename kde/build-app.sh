#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=target/kde
mkdir -p "$out"
version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml)
moc=$(pkg-config --variable=libexecdir Qt6Core)/moc
if ! test -x "$moc"; then moc=moc; fi
"$moc" $(pkg-config --cflags Qt6Quick) kde/app/desktop.h -o "$out/moc_desktop.cpp"
c++ -O2 -std=c++20 -fPIC -Ikde/app -DCEREBRUM_VERSION="\"$version\"" \
    kde/app/main.cpp kde/app/desktop.cpp "$out/moc_desktop.cpp" -o "$out/cerebrum.new" \
    $(pkg-config --cflags --libs Qt6Quick Qt6DBus Qt6Concurrent)
mv "$out/cerebrum.new" "$out/cerebrum"
cp -R kde/app/*.qml kde/app/icons "$out/"
