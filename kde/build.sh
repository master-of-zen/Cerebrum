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
qsb=$(pkg-config --variable=bindir Qt6Core)/qsb
if ! test -x "$qsb"; then qsb=qsb; fi
for shader in graph.vert graph.frag stars.frag; do
    "$qsb" --qt6 -o "$native/$shader.qsb.new" "kde/shaders/$shader"
    mv "$native/$shader.qsb.new" "$native/$shader.qsb"
done
cp target/release/cerebrum-worker "$native/worker.new"
mv "$native/worker.new" "$native/cerebrum-worker"
mkdir -p "$native/sample"
cp -R examples/vault/. "$native/sample/"
moc=$(pkg-config --variable=libexecdir Qt6Core)/moc
if ! test -x "$moc"; then moc=moc; fi
"$moc" $(pkg-config --cflags Qt6Quick) kde/bridge.cpp -o target/kde/bridge.moc
c++ -O3 -std=c++20 -shared -fPIC -Itarget/kde -Ikde kde/bridge.cpp -o "$native/libcerebrum.so.new" $(pkg-config --cflags --libs Qt6Quick) -ldl
mv "$native/libcerebrum.so.new" "$native/libcerebrum.so"
cp kde/Preview.qml kde/Observatory.qml target/kde/
kde/build-app.sh
