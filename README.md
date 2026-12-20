# Cerebrum

<video src="preview.mp4" width="1920" height="1080" controls></video>

Cerebrum turns your Obsidian vault or Markdown folder into a live wallpaper
for KDE Plasma 6. See your notes and links as a 2D graph or a 3D constellation.
Both update as you edit.

Cerebrum reads your notes locally and never modifies them. Obsidian is optional.

## Install

Download an [x86-64 package](https://github.com/master-of-zen/Cerebrum/releases)
built on Arch Linux.

| Installation             | Command                                                |
| ------------------------ | ------------------------------------------------------ |
| Per user (Python 3)      | `python3 ./Cerebrum-0.6.0-x86_64.pyz`                  |
| System-wide (Arch Linux) | `sudo pacman -U ./cerebrum-0.6.0-1-x86_64.pkg.tar.zst` |

## Set your wallpaper

1. Open **Cerebrum** from the application menu and select a display.
2. Click **Open folder…** on the sample screen, press **Ctrl+O**, or drop
   a local Markdown folder onto the preview. You can also keep the sample.
3. Pick **2D** or **3D** and click **Apply wallpaper**.

The wallpaper keeps running after you close the app. Press **F1** for
controls or see the [guide to labels, presets and troubleshooting](kde/USAGE.md).

## Build from source

Requires stable Rust, a C++20 compiler, pkg-config, Python 3, Kirigami,
and Qt 6 (Core, D-Bus, Concurrent, Quick, QML, SVG and Shader Tools with `qsb`).

- `./kde/preview.sh` opens the [sample vault](examples/vault) without installing.
- `./kde/build.sh && ./target/kde/cerebrum --sample` opens the desktop app
  without installing. Applying requires an installed wallpaper.
- `./kde/install.sh` builds and installs Cerebrum for the current user.
- `./kde/test.sh` checks the QML with `qmllint` and runs the UI, worker and
  session tests. It also requires Qt Quick Test and `xvfb-run`.
