#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
kde/build.sh
cp kde/tst_*.qml target/kde/
export QT_QPA_PLATFORM=xcb
# The UI tests create and remove presets only in a temporary library.
python3 - <<'PY'
import os, subprocess, tempfile
from pathlib import Path
qt = subprocess.check_output(["pkg-config","--variable=bindir","Qt6Core"],text=True).strip()
with tempfile.TemporaryDirectory() as config:
    env=dict(os.environ, XDG_CONFIG_HOME=config)
    for test in sorted(Path("kde").glob("tst_*.qml")):
        subprocess.run(["xvfb-run","-a",qt+"/qmltestrunner","-input","target/kde/"+test.name],env=env,check=True)
PY
python3 kde/test-worker.py
