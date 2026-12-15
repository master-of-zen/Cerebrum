# Cerebrum

Cerebrum turns your Obsidian vault or Markdown folder into a live wallpaper
for KDE Plasma 6. See your notes and links as a 2D graph or a 3D constellation.
Both update as you edit.

Cerebrum reads your notes locally and never modifies them. Obsidian is optional.

## Install

Download an [x86-64 package](https://github.com/master-of-zen/Cerebrum/releases)
built on Arch Linux.

| Installation | Command |
| --- | --- |
| Per user (Python 3) | `python3 ./Cerebrum-0.4.0-x86_64.pyz` |
| System-wide (Arch Linux) | `sudo pacman -U ./cerebrum-0.4.0-1-x86_64.pkg.tar.zst` |

## Set your wallpaper

1. Open **Cerebrum** from the application menu and select a display.
2. Press **Ctrl+O** to choose a folder, or select **Use sample vault**
   from the vault menu.
3. Pick **2D** or **3D** and click **Apply wallpaper**.

The wallpaper keeps running after you close the app.

## Build from source

Requires stable Rust, a C++20 compiler, pkg-config, Python 3, Kirigami,
and Qt 6 (Core, D-Bus, Concurrent, Quick, QML, SVG and Shader Tools with `qsb`).

- `./kde/preview.sh` opens the [sample vault](examples/vault) without installing.
- `./kde/install.sh` builds and installs Cerebrum for the current user.
