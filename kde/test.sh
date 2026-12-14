#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
kde/build.sh
cp kde/tst_*.qml target/kde/
export QT_QPA_PLATFORM=xcb
# Keep both the preset library and editable test notes in a temporary directory.
python3 - <<'PY'
import os, subprocess, tempfile
from pathlib import Path
qt = subprocess.check_output(["pkg-config","--variable=bindir","Qt6Core"],text=True).strip()
with tempfile.TemporaryDirectory() as config:
    env=dict(os.environ, XDG_CONFIG_HOME=config)
    for test in sorted(Path("kde").glob("tst_*.qml")):
        command = ["xvfb-run","-a",qt+"/qmltestrunner","-input","target/kde/"+test.name]
        if test.stem != "tst_session":
            subprocess.run(command,env=env,check=True)
            continue
        vault = Path(config)/"session-vault"
        vault.mkdir()
        for name, text in zip("ABCDE", ("[[B]]", "[[C]]", "", "[[E]]", "")):
            (vault/(name+".md")).write_text(text)
        # Let Qt finish each assertion before the test host edits its fixture.
        with subprocess.Popen(command,env=env,stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT,text=True) as runner:
            for line in runner.stdout:
                print(line, end="", flush=True)
                if "SESSION_ADD_LINKS" in line:
                    (vault/"A.md").write_text("[[B]] [[B]] [[C]] [[D]]")
                if "SESSION_UNDO" in line:
                    (vault/"A.md").write_text("[[B]]")
            if runner.wait():
                raise SystemExit(runner.returncode)
PY
python3 kde/test-worker.py
if [ "$(uname -s)" = Linux ]; then python3 kde/test-session.py; fi
