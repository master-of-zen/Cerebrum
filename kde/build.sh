#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if command -v rustup >/dev/null 2>&1; then
    cargo +stable build --release --locked -p cerebrum-worker
else
    cargo build --release --locked -p cerebrum-worker
fi
out=target/kde/io.github.master_of_zen.cerebrum
mkdir -p "$out"
cp -R kde/package/. "$out/"
native="$out/contents/ui/native"
qtbin=$(pkg-config --variable=bindir Qt6Core)
qsb="$qtbin/qsb"
if ! test -x "$qsb"; then qsb=qsb; fi
for shader in graph.vert graph.frag stars.frag; do
    "$qsb" --qt6 -o "$native/$shader.qsb.new" "kde/shaders/$shader"
    mv "$native/$shader.qsb.new" "$native/$shader.qsb"
done
cp target/release/cerebrum-worker "$native/worker.new"
mv "$native/worker.new" "$native/cerebrum-worker"
mkdir -p "$native/sample"
cp -R examples/vault/. "$native/sample/"
libexec=$(pkg-config --variable=libexecdir Qt6Core)
moc="$libexec/moc"
if ! test -x "$moc"; then moc=moc; fi
registrar="$libexec/qmltyperegistrar"
if ! test -x "$registrar"; then registrar=qmltyperegistrar; fi
"$moc" --output-json $(pkg-config --cflags Qt6Quick) kde/bridge.h -o target/kde/moc_bridge.cpp
# Describe the plugin and its Qt base types for QML tools. The plugin itself
# registers the same classes at runtime under the URI of the directory import.
qtpaths="$qtbin/qtpaths"
if ! test -x "$qtpaths"; then qtpaths=qtpaths6; fi
meta=$("$qtpaths" --query QT_INSTALL_ARCHDATA)/metatypes
foreign=
for module in core gui qml quick; do
    foreign="${foreign:+$foreign,}$meta/qt6${module}_metatypes.json"
done
"$registrar" --import-name Cerebrum.Native --major-version 1 --minor-version 0 \
    --foreign-types="$foreign" --generate-qmltypes="$native/cerebrum.qmltypes" \
    target/kde/moc_bridge.cpp.json >/dev/null
c++ -O3 -std=c++20 -shared -fPIC -Ikde kde/bridge.cpp target/kde/moc_bridge.cpp \
    -o "$native/libcerebrum.so.new" $(pkg-config --cflags --libs Qt6Quick) -ldl
mv "$native/libcerebrum.so.new" "$native/libcerebrum.so"
cp kde/Preview.qml kde/Observatory.qml target/kde/
kde/build-app.sh
