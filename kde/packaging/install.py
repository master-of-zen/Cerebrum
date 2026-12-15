#!/usr/bin/env python3
"""Install from the local Qt build, or run as a self-contained Python zipapp."""
import argparse
import contextlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile

PLUGIN = "io.github.master_of_zen.cerebrum"
ENTRY = PLUGIN + ".desktop"
APP = "cerebrum"
MARKER = ".cerebrum-install"
SOURCE = Path(__file__).resolve().parent
ROOT = SOURCE.parents[1]
BUILD = ROOT / "target/kde"
BUNDLED = zipfile.is_zipfile(sys.argv[0])
DATA = Path(os.environ.get("XDG_DATA_HOME") or Path.home()/".local/share")
STATE = Path(os.environ.get("XDG_STATE_HOME") or Path.home()/".local/state")
BIN = Path.home()/".local/bin"


def resources(build):
    """The explicit list keeps other build output and local previews private."""
    yield build/APP, Path(APP)
    yield build/"Observatory.qml", Path("Observatory.qml")
    for f in sorted((ROOT/"kde/app").glob("*.qml")):
        yield build/f.name, Path(f.name)
    yield build/"icons/cerebrum.svg", Path("icons/cerebrum.svg")
    package = ROOT/"kde/package"
    for pattern in ("metadata.json", "contents/config/*.xml", "contents/ui/*.qml",
                    "contents/ui/*.js", "contents/ui/native/qmldir"):
        for f in sorted(package.glob(pattern)):
            relative = Path(PLUGIN)/f.relative_to(package)
            yield build/relative, relative
    native = Path(PLUGIN)/"contents/ui/native"
    for name in ("cerebrum-worker", "libcerebrum.so", "cerebrum.qmltypes", "graph.vert.qsb",
                 "graph.frag.qsb", "stars.frag.qsb"):
        yield build/native/name, native/name
    sample = ROOT/"examples/vault"
    for f in sorted(sample.rglob("*.md")):
        yield f, native/"sample"/f.relative_to(sample)
    yield SOURCE/ENTRY, Path(ENTRY)
    yield ROOT/"LICENSE", Path("LICENSE")
    yield ROOT/"kde/USAGE.md", Path("USAGE.md")


def bundle(output):
    with output.open("wb") as stream:
        stream.write(b"#!/usr/bin/env python3\n")
        with zipfile.ZipFile(stream, "w", zipfile.ZIP_DEFLATED) as files:
            files.write(__file__, "__main__.py")
            for f, relative in resources(BUILD):
                files.write(f, "files/" + str(relative))
    output.chmod(0o755)


@contextlib.contextmanager
def payload():
    with tempfile.TemporaryDirectory(prefix="cerebrum-") as temp:
        src = Path(temp) / "files"
        if BUNDLED:
            with zipfile.ZipFile(sys.argv[0]) as files:
                files.extractall(temp)
        else:
            for f, relative in resources(BUILD):
                (src/relative).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(f, src/relative)
        for f in [src/APP, src/PLUGIN/"contents/ui/native/cerebrum-worker"]:
            f.chmod(0o755)
        yield src


def executable(path):
    # Escape Desktop Entry strings first for Exec argument parsing, then for
    # the desktop file itself. Literal percent signs are not field codes.
    value = str(path)
    if any(ch in value for ch in "\r\n"):
        raise SystemExit("The launcher path must fit on one line.")
    for ch in ('\\', '"', '$', chr(96)):
        value = value.replace(ch, '\\'+ch)
    return '"' + value.replace('\\', '\\\\').replace('%', '%%') + '"'


def stage(src, data, binary, system):
    app = data / APP
    plugin = data / "plasma/wallpapers" / PLUGIN
    icon = data / "icons/hicolor/scalable/apps" / (PLUGIN+".svg")
    entry = data / "applications" / ENTRY
    for folder in [app, icon.parent, entry.parent, plugin.parent, binary]:
        folder.mkdir(parents=True, exist_ok=True)
    shutil.copytree(src/PLUGIN, plugin)
    shutil.copytree(src/"icons", app/"icons")
    shutil.copy2(app/"icons/cerebrum.svg", icon)
    for f in src.glob("*.qml"):
        shutil.copy2(f, app/f.name)
    (app/PLUGIN).symlink_to(Path("../plasma/wallpapers")/PLUGIN)
    launcher = binary/APP
    if system:
        shutil.copy2(src/APP, launcher)
        # Keep architecture-specific files under /usr/lib in the Arch package.
        native = plugin / "contents/ui/native"
        lib = binary.parent / "lib" / APP
        lib.parent.mkdir(parents=True, exist_ok=True)
        native.rename(lib)
        native.symlink_to(os.path.relpath(lib, native.parent))
        command = "/usr/bin/cerebrum"
    else:
        shutil.copy2(src/APP, app/APP)
        shutil.copy2(src/"LICENSE", app/"LICENSE")
        shutil.copy2(src/"USAGE.md", app/"USAGE.md")
        (app/MARKER).write_text(PLUGIN+"\n")
        launcher.symlink_to(DATA/APP/APP)
        command = executable(BIN/APP)
    entry.write_text((src/ENTRY).read_text().replace("Exec=cerebrum", "Exec="+command))


def update_menu():
    for command in (["update-desktop-database", DATA/"applications"],
                    ["kbuildsycoca6", "--noincremental"]):
        if shutil.which(command[0]):
            subprocess.run(command, check=False, stdout=subprocess.DEVNULL)


def user_paths():
    return [DATA/"plasma/wallpapers"/PLUGIN, DATA/APP, BIN/APP,
            DATA/"icons/hicolor/scalable/apps"/(PLUGIN+".svg"), DATA/"applications"/ENTRY]


def validate_targets(uninstall):
    plugin, app, launcher, icon, entry = user_paths()
    if not DATA.is_absolute() or not STATE.is_absolute():
        raise SystemExit("Use absolute XDG data and state directories.")
    marker = app/MARKER
    owned = marker.is_file() and not marker.is_symlink() and marker.read_text().strip() == PLUGIN
    if app.is_symlink() or (app.exists() and not owned):
        raise SystemExit(f"Refusing to replace an unrelated directory at {app}")
    if uninstall and not owned:
        raise SystemExit("No per-user Cerebrum app was installed by this installer.")
    if plugin.exists() or plugin.is_symlink():
        try:
            metadata = json.loads((plugin/"metadata.json").read_text())
            if plugin.is_symlink() or metadata["KPlugin"]["Id"] != PLUGIN:
                raise ValueError
        except (OSError, KeyError, TypeError, ValueError):
            raise SystemExit(f"Unexpected wallpaper at {plugin}") from None
    if (launcher.is_symlink() or launcher.exists()) and not (
            launcher.is_symlink() and launcher.readlink() == app/APP):
        raise SystemExit(f"Another program already owns {launcher}")
    for f in [icon, entry]:
        if f.is_symlink() or (f.exists() and (not owned or not f.is_file())):
            raise SystemExit(f"Another installation already owns {f}")


def install(src):
    validate_targets(False)
    plugin, app, *_ = user_paths()
    if plugin.exists() and not app.exists():
        backups = STATE / "cerebrum/backups"
        backups.mkdir(parents=True, exist_ok=True)
        backup = Path(tempfile.mkdtemp(dir=backups, prefix="before-app-"))
        shutil.copytree(plugin, backup/PLUGIN, symlinks=True)
        print("Previous wallpaper package saved in", backup)
    renderer = "contents/ui/native/libcerebrum.so"
    reload = plugin.exists() and (not (plugin/renderer).is_file() or
        (src/PLUGIN/renderer).read_bytes() != (plugin/renderer).read_bytes())
    DATA.mkdir(parents=True, exist_ok=True)
    BIN.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=DATA) as work, tempfile.TemporaryDirectory(dir=BIN) as commands:
        work, commands = Path(work), Path(commands)
        stage(src, work, commands, False)
        # Rename whole packages. Never truncate binaries loaded by Plasma.
        changes = []
        try:
            for i, target in enumerate(user_paths()):
                target.parent.mkdir(parents=True, exist_ok=True)
                new = commands/APP if target == BIN/APP else work/target.relative_to(DATA)
                old = new.parent/(".previous-" + str(i))
                if target.exists() or target.is_symlink():
                    target.rename(old)
                changes.append((target, new, old))
                new.rename(target)
        except BaseException:
            for target, new, old in reversed(changes):
                if target.exists() or target.is_symlink():
                    target.rename(new)
                if old.exists() or old.is_symlink():
                    old.rename(target)
            raise
    update_menu()
    print("Installed Cerebrum. Open it in the application menu or run", BIN/APP)
    if reload:
        print("The native renderer changed. Restart Plasma Shell or sign out and back in to load it.")


def uninstall():
    validate_targets(True)
    for target in reversed(user_paths()):
        if target.is_symlink() or target.is_file():
            target.unlink()
        elif target.is_dir():
            shutil.rmtree(target)
    update_menu()
    print("Removed the per-user app and wallpaper. Presets and vaults were kept.")


def main():
    parser = argparse.ArgumentParser(description="Install Cerebrum for this user on KDE Plasma 6.")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--uninstall", action="store_true", help="remove after switching to another wallpaper")
    if not BUNDLED:
        mode.add_argument("--bundle", type=Path, help="create a portable per-user installer")
        mode.add_argument("--pkgdir", type=Path, help="stage the Arch package in an empty directory")
    args = parser.parse_args()
    if not BUNDLED and args.bundle:
        bundle(args.bundle)
    elif not BUNDLED and args.pkgdir:
        with payload() as src:
            stage(src, args.pkgdir/"usr/share", args.pkgdir/"usr/bin", True)
    elif os.getuid() == 0:
        raise SystemExit("Run the per-user installer as your desktop user, without sudo.")
    elif args.uninstall:
        uninstall()
    else:
        with payload() as src:
            install(src)


if __name__ == "__main__":
    main()
