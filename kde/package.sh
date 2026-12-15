#!/bin/bash
# Build the per-user installer and a native Arch package from one source tree.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml)
name="cerebrum-$version"
dest="$PWD/target/packages"
arch="$dest/arch"
mkdir -p "$arch"
desktop-file-validate kde/packaging/*.desktop
./kde/build.sh
installer="Cerebrum-$version-$(uname -m).pyz"
python3 kde/packaging/install.py --bundle "$dest/$installer"
python3 kde/test-install.py "$dest/$installer"

# Only ship source inputs, never the preview output, presets, or a user's vault.
tar --sort=name --owner=0 --group=0 --numeric-owner --exclude='__pycache__' \
    --transform="s,^,$name/," -czf "$arch/$name.tar.gz" \
    Cargo.toml Cargo.lock LICENSE README.md crates examples/vault kde
hash=$(sha256sum "$arch/$name.tar.gz" | cut -d' ' -f1)
sed "s/@VERSION@/$version/g; s/@SHA256@/$hash/g" kde/packaging/PKGBUILD.in > "$arch/PKGBUILD"
cd "$arch"
export PKGDEST="$dest" PKGEXT=.pkg.tar.zst
makepkg --cleanbuild --clean --force
cd "$dest"
pkg="$name-1-$(uname -m).pkg.tar.zst"
sha256sum "$installer" "$pkg" > SHA256SUMS
echo "Packages in $dest"
cat SHA256SUMS
