#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
# Everything CI used to check runs here. Start with the fast checks.
version=$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml)
if ! grep -q "\"Version\": \"$version\"" kde/package/metadata.json; then
    echo "Cargo.toml and kde/package/metadata.json have different versions" >&2
    exit 1
fi
if command -v rustup >/dev/null 2>&1; then
    cargo() { command cargo +stable "$@"; }
fi
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
kde/build.sh
cp kde/tst_*.qml target/kde/
export QT_QPA_PLATFORM=xcb
# Keep both the preset library and editable test notes in a temporary directory.
python3 - <<'PY'
import os, subprocess, tempfile
from pathlib import Path
qt = subprocess.check_output(["pkg-config","--variable=bindir","Qt6Core"],text=True).strip()
# Lint the built layout so imports resolve the same plugin and type data as the app.
# Use source filenames to exclude stale files from earlier builds.
build = Path("target/kde")
ui = build / "io.github.master_of_zen.cerebrum/contents/ui"
sources = [build / p.name for folder in ("kde", "kde/app") for p in Path(folder).glob("*.qml")]
sources += [ui / p.name for p in Path("kde/package/contents/ui").iterdir() if p.suffix in (".qml", ".js")]
subprocess.run([qt+"/qmllint", "--ignore-settings", "--max-warnings", "0", *sorted(sources)], check=True)
print(f"QML lint passed for {len(sources)} files", flush=True)
with tempfile.TemporaryDirectory() as config:
    env=dict(os.environ, XDG_CONFIG_HOME=config)
    for test in sorted(Path("kde").glob("tst_*.qml")):
        command = ["xvfb-run","-a",qt+"/qmltestrunner","-input",build/test.name]
        if test.stem == "tst_app":
            for folder in ("Active", "Archive"):
                vault = Path(config)/"duplicates"/folder
                vault.mkdir(parents=True)
                (vault/"Plan.md").write_text("[[Missing]]")
            # Qt's fallback theme provides multiple bindings per standard key.
            # Exercise a clean preview-only launch even on a KDE build host.
            preview = env.copy()
            for key in ("XDG_CURRENT_DESKTOP", "KDE_FULL_SESSION", "QT_QPA_PLATFORMTHEME"):
                preview.pop(key, None)
            subprocess.run(command,env=preview,check=True)
            continue
        if test.stem != "tst_session":
            subprocess.run(command,env=env,check=True)
            continue
        activity = Path(config)/"session-vault"
        recovery = Path(config)/"recovery-vault"
        crash = Path(config)/"crash-vault"
        crash.mkdir()
        for name in "AB":
            (crash/(name+".md")).touch()
        for vault in (activity, recovery):
            vault.mkdir()
            for name, text in zip("ABCDE", ("[[B]]", "[[C]]", "", "[[E]]", "")):
                (vault/(name+".md")).write_text(text)
        # Let Qt finish each assertion before the test host edits its fixture.
        with subprocess.Popen(command,env=env,stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT,text=True) as runner:
            for line in runner.stdout:
                print(line, end="", flush=True)
                if "SESSION_ADD_LINKS" in line:
                    (activity/"A.md").write_text("[[B]] [[B]] [[C]] [[D]]")
                if "SESSION_KILL_WORKER" in line:
                    subprocess.run(["pkill","-KILL","-f",f"cerebrum-worker serve {crash}"],check=True)
                if "SESSION_CRASH_EDIT" in line:
                    (crash/"C.md").touch()
                if "SESSION_UNDO" in line:
                    (activity/"A.md").write_text("[[B]]")
                if "SESSION_INSERT" in line:
                    (recovery/"AB.md").write_text("[[Missing]]")
                if "SESSION_REMOVE" in line:
                    (recovery/"B.md").unlink()
                if "SESSION_BAD_NOTE" in line:
                    (recovery/"AB.md").write_bytes(b"\xff")
                if "SESSION_FIX_NOTE" in line:
                    (recovery/"AB.md").write_text("[[Missing]]")
                if "SESSION_CHECK_SOURCES" in line:
                    (recovery/"C.md").write_text("[[Missing]]")
                    (recovery/"E.md").write_text("[[Missing]]")
            if runner.wait():
                raise SystemExit(runner.returncode)
PY
python3 kde/test-worker.py
if [ "$(uname -s)" = Linux ]; then python3 kde/test-session.py; fi
