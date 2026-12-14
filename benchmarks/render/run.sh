#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p target
c++ -std=c++20 -fPIC -O3 host.cpp -o target/host $(pkg-config --cflags --libs Qt6Quick)
export QT_QPA_PLATFORM=xcb QT_SCALE_FACTOR=1
cargo +stable run --release --locked
