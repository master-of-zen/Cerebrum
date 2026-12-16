"""Exercise the actual bundle and Arch staging without touching the desktop."""
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import zipfile

PLUGIN = "io.github.master_of_zen.cerebrum"
ROOT = Path(__file__).resolve().parents[1]
INSTALLER = ROOT / "kde/packaging/install.py"


def test_installer(root):
    home = root / "Home with 50% 'λ' spaces"
    data = home / "my data"
    state = home / "state"
    env = dict(os.environ, HOME=str(home), XDG_DATA_HOME=str(data),
               XDG_CONFIG_HOME=str(home / "config"), XDG_STATE_HOME=str(state),
               XDG_CACHE_HOME=str(home / "cache"), XDG_RUNTIME_DIR=str(home / "run"),
               DBUS_SESSION_BUS_ADDRESS="unix:path=" + str(root / "no-session"),
               QT_QPA_PLATFORM="offscreen")
    (home / "run").mkdir(mode=0o700, parents=True)

    def run(*args, success=True):
        proc = subprocess.run(args, env=env, capture_output=True, text=True, timeout=30)
        assert (proc.returncode == 0) == success, (args, proc.stdout, proc.stderr)
        return proc.stdout if success else proc.stderr

    if len(sys.argv) == 2:
        bundle = Path(sys.argv[1]).resolve()
    else:
        bundle = root / "install.pyz"
        run(sys.executable, INSTALLER, "--bundle", bundle)
    with zipfile.ZipFile(bundle) as archive:
        files = archive.namelist()
        markdown = [name for name in files if name.endswith(".md")]
        assert len(markdown) == 6 and "files/USAGE.md" in markdown
        assert sum("/native/sample/" in name for name in markdown) == 5
        assert not any("tst_" in name or "presets.json" in name for name in files)
    package = root / "package"
    run(sys.executable, INSTALLER, "--pkgdir", package)
    prefix = package / "usr"
    assert (prefix / "share/cerebrum" / PLUGIN / "contents/ui/native").resolve(strict=True) == prefix / "lib/cerebrum"
    assert (prefix / "lib/cerebrum/cerebrum.qmltypes").is_file()
    arch_version = run(prefix / "bin/cerebrum", "--version")
    assert arch_version.startswith("cerebrum ")
    if os.getuid() == 0:
        assert "without sudo" in run(sys.executable, bundle, success=False)
        return

    launcher = home / ".local/bin/cerebrum"
    plugin = data / "plasma/wallpapers" / PLUGIN
    entry = data / "applications" / (PLUGIN + ".desktop")
    icon = data / "icons/hicolor/scalable/apps" / (PLUGIN + ".svg")
    app = data / "cerebrum"
    library = home / "config/cerebrum/presets.json"
    library.parent.mkdir(parents=True)
    library.write_text("keep my presets")
    # Check collisions before modifying an older wallpaper-only installation.
    plugin.mkdir(parents=True)
    (plugin / "metadata.json").write_text('{"KPlugin":{"Id":"' + PLUGIN + '"}}')
    (plugin / "legacy").write_text("original")
    launcher.parent.mkdir(parents=True)
    launcher.write_text("unrelated")
    assert "already owns" in run(sys.executable, bundle, success=False)
    assert launcher.read_text() == "unrelated" and (plugin / "legacy").is_file()
    launcher.unlink()
    for _ in range(2):
        run(sys.executable, bundle)
        assert run(launcher, "--version") == arch_version
        assert (app / PLUGIN).samefile(plugin)
        assert (app / "App.qml").is_file() and icon.is_file()
        assert (app / "USAGE.md").read_bytes() == (ROOT / "kde/USAGE.md").read_bytes()
        assert (app / "NoteFinder.qml").is_file() and (app / "PreviewHelp.qml").is_file()
        assert (app / "NotePath.qml").is_file()
        assert (plugin / "contents/ui/HexField.qml").is_file()
        assert "50%%" in entry.read_text()
        native = plugin / "contents/ui/native"
        assert (native / "cerebrum.qmltypes").is_file()
        assert "Notes: 5" in run(native / "cerebrum-worker", "scan", native / "sample")
    backups = list((state / "cerebrum/backups").glob("before-app-*"))
    assert len(backups) == 1 and (backups[0] / PLUGIN / "legacy").read_text() == "original"
    run(sys.executable, bundle, "--uninstall")
    for f in (app, plugin, launcher, entry, icon):
        assert not f.exists() and not f.is_symlink()
    assert library.read_text() == "keep my presets"


if __name__ == "__main__":
    with TemporaryDirectory() as tmp:
        test_installer(Path(tmp))
    print("Cerebrum package checks passed")
