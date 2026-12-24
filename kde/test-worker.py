"""Exercise the real framed worker using only disposable notes."""
import json
import os
import select
import struct
import subprocess
import tempfile
import time
from pathlib import Path


def read(size):
    result = bytearray()
    while len(result) < size:
        assert select.select([worker.stdout], [], [], 5)[0], "worker timed out"
        part = os.read(worker.stdout.fileno(), size - len(result))
        assert part, "worker exited early"
        result.extend(part)
    return result


def frame(spatial=False, options=""):
    worker.stdin.write(f"900 600 0 -1 -1 0 {int(spatial)} 0 0 1 {options}\n".encode())
    worker.stdin.flush()
    size, = struct.unpack("<I", read(4))
    payload = read(size)
    length, focus, flags = struct.unpack_from("<IiI", payload)
    assert focus == -1 and flags & 1 == spatial
    meta = json.loads(payload[12:12+length]) if length else None
    points = list(struct.iter_unpack("<fff" if spatial else "<ff", payload[12+length:]))
    return meta, points, flags >> 1


def settled(options=""):
    time.sleep(0.95)
    meta, points, phase = frame(options=options)
    assert not phase and "transition" not in meta
    assert len(points) == len(meta["nodes"])
    return meta, points


def colors(setting, legend=False, paths=False):
    command = json.dumps({"setting": setting, "legend": legend, "paths": paths})
    worker.stdin.write(f"colors {command}\n".encode())


with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    with subprocess.Popen(["target/release/cerebrum-worker", "serve", folder],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
        try:
            assert frame() == ({"nodes": [], "links": []}, [], 0)
            (root/"A.md").write_text("[[B]]")
            (root/"B.md").write_text("")
            assert read(4) == bytes(4)
            meta, points, start = frame()
            assert meta["links"] == [[0, 1]] and len(points) == 2
            assert meta["transition"]["addedLinks"] == [0]
            time.sleep(.15)
            meta, points, mid = frame(True)
            assert not meta and start < mid <= 1001 and len(points) == 2
            _, positions = settled()
            (root/"A.md").write_text("Plain text edit [[B]]")
            assert not select.select([worker.stdout], [], [], 0.55)[0]
            assert frame() == (None, positions, 0)
            # A new unresolved reference changes the report without rebuilding
            # positions, replaying the last pulse or sending the missing name.
            (root/"A.md").write_text("[[B]] [[Missing private title]]")
            assert read(4) == bytes(4)
            report = {"unresolved": 1, "ambiguous": 0, "issue": None, "sources": [[0, 1, 0]]}
            assert frame() == ({"report": report}, positions, 0)
            # Identical totals can hide a different source note.
            (root/"A.md").write_text("[[B]]")
            (root/"B.md").write_text("[[Missing private title]]")
            assert read(4) == bytes(4)
            assert frame() == ({"report": dict(report, sources=[[1, 1, 0]])}, positions, 0)
            (root/"B.md").write_text("")
            (root/"A.md").write_text("[[B]] [[Missing private title]]")
            assert read(4) == bytes(4)
            assert frame() == ({"report": report}, positions, 0)
            (root/"A.md").write_bytes(b"\xff")
            assert read(4) == bytes(4)
            assert frame() == ({"report": dict(report, issue="encoding")}, positions, 0)
            assert frame() == (None, positions, 0)
            colors({}, paths=True)
            meta, points, phase = frame()
            assert points == positions and not phase
            assert meta["unreadableNote"] == "A.md" and meta["nodes"][0][0] == "A.md"
            assert meta["report"] == dict(report, issue="encoding")
            colors({})
            meta, _, _ = frame()
            assert "unreadableNote" not in meta and meta["nodes"][0][0] == "A"
            (root/"A.md").write_text("[[B]] [[Missing private title]]")
            assert read(4) == bytes(4)
            assert frame() == ({"report": report}, positions, 0)
            (root/"A.md").unlink()
            assert read(4) == bytes(4)
            meta, points, phase = frame()
            assert not meta["links"] and len(points) == 2 and phase
            assert meta["report"] == dict(report, unresolved=0, sources=[])
            assert meta["transition"]["removedLinks"] == [[1, 0]]
            assert len(meta["transition"]["removed"]) == 1
            # Two more changes during the fade must yield the latest graph.
            (root/"C.md").write_text("[[B]]")
            (root/"D.md").write_text("[[C]]")
            assert read(4) == bytes(4)
            meta, points, phase = frame(True)
            assert phase and len(points) == 3 and len(meta["links"]) == 2
            meta, points = settled()
            assert [node[0] for node in meta["nodes"]] == ["B", "C", "D"]
            # The native bridge's full 2D request includes picking scale,
            # minimal style, speed, four forces and the camera hold flag.
            default = "0.6 1 1 100 100 100 100 0"
            minimal, _, phase = frame(options=default)
            assert not phase and minimal["nodes"][0][1] != meta["nodes"][0][1]
            adjusted = "0.6 1 3 100 175 100 100 1"
            meta, _, phase = frame(options=adjusted)
            assert meta is None and phase == 1 << 10  # physics only, no fade
            deadline = time.monotonic() + 5
            while phase:
                assert time.monotonic() < deadline, "physics did not settle"
                time.sleep(0.05)
                meta, resting, phase = frame(options=adjusted)
                assert meta is None
            assert frame(options=adjusted) == (None, resting, 0)
            assert not select.select([worker.stdout], [], [], 0.15)[0]
            # Galaxy moves the actual layout without triggering a rescan,
            # an endless settling flag, or any 3D camera motion.
            orbit = adjusted + " 1"
            assert frame(options=orbit) == (None, resting, 0)
            time.sleep(.12)
            meta, spun, phase = frame(options=orbit)
            assert not meta and not phase and spun != resting
            assert frame(options=adjusted) == (None, spun, 0)
            time.sleep(.12)
            assert frame(options=adjusted) == (None, spun, 0)
            _, space, phase = frame(True, orbit)
            assert not phase
            time.sleep(.12)
            assert frame(True, orbit) == (None, space, 0)
            assert frame(options=orbit)[1] == spun
            resting = spun
            # A style or attribute edit must not restart physics or flash links.
            rules = {"mode": "groups", "groups": [
                {"query": "tag:#work", "color": "#ab00fe"},
                {"query": "[status:done]", "color": "#000001"}]}
            colors(rules)
            def paint(expected):
                meta, locations, phase = frame(options=adjusted)
                assert set(meta) == {"paint"} and not phase and locations == resting
                assert meta["paint"]["colors"] == expected
                assert frame(options=adjusted) == (None, resting, 0)
                return meta["paint"]["stats"]

            assert paint([None] * 3)["counts"] == [0, 0]
            (root/"B.md").write_text("---\nstatus: done\n---\n")
            assert read(4) == bytes(4)
            assert paint([1, None, None])["counts"] == [0, 1]
            (root/"B.md").write_text("---\nstatus: done\n---\n#Work/Planning")
            assert read(4) == bytes(4)
            assert paint([0xab00fe, None, None])["counts"] == [1, 0]
            (root/"B.md").write_text("#Work/Planning and more prose")
            assert not select.select([worker.stdout], [], [], .6)[0]
            colors({"mode": "automatic", "by": "tag"})
            meta, locations, phase = frame(options=adjusted)
            assert locations == resting and not phase
            rgb = meta["paint"]["colors"][0]
            assert rgb is not None and meta["paint"]["stats"]["legend"] == []
            colors({"mode": "automatic", "by": "tag"}, True)
            assert paint([rgb, None, None])["legend"][0]["name"] == "#work/planning"
            colors({})
            assert paint([])["matched"] == 0
            (root/"B.md").write_text("#work")
            assert not select.select([worker.stdout], [], [], .6)[0]
            colors(rules)
            assert paint([0xab00fe, None, None])["counts"] == [1, 0]
            (root/"E.md").write_text("[[B]] #work")
            assert read(4) == bytes(4), "idle worker must wake the host"
            meta, _, phase = frame(options=adjusted)
            assert 1 <= phase <= 1001 and meta["transition"]["addedLinks"] == [2]
            assert meta["paint"]["colors"] == [0xab00fe, None, None, 0xab00fe]
            meta, points = settled(adjusted)
            assert meta["paint"]["stats"]["counts"] == [2, 0]
            assert len(points) == 4 and frame(options=adjusted) == (None, points, 0)
            (root/"E.md").unlink()
            assert read(4) == bytes(4)
            meta, _, phase = frame(options=adjusted)
            assert phase and meta["transition"]["removedColors"] == [0xab00fe]
            assert meta["paint"]["colors"] == [0xab00fe, None, None]
            worker.stdin.close()
            assert worker.wait(timeout=3) == 0
        finally:
            if worker.poll() is None:
                worker.kill()

# Editors and sync tools can replace the whole directory before the debounce
# expires. A successful first scan of its replacement does not prove it is live.
with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)/"notes"
    root.mkdir()
    (root/"Old.md").write_text("")
    with subprocess.Popen(["target/release/cerebrum-worker", "serve", root],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
        assert frame()[0]["nodes"][0][0] == "Old"
        root.rename(root.with_name("moved"))
        root.mkdir()
        (root/"New.md").write_text("")
        assert read(4) == bytes(4)
        assert frame()[0]["nodes"][0][0] == "New"
        (root/"Extra.md").write_text("[[New]]")
        assert read(4) == bytes(4)
        assert frame()[0]["links"] == [[0, 1]]
        root.rename(root.with_name("removed"))
        assert read(4) == bytes(4)
        assert frame()[0]["report"]["issue"] == "missing"
        # No manual Retry is available on an applied wallpaper.
        root.mkdir()
        (root/"Returned.md").write_text("")
        assert read(4) == bytes(4)
        meta = frame()[0]
        assert meta["report"]["issue"] is None and meta["nodes"][0][0] == "Returned"

    root = Path(folder)/"offline"
    with subprocess.Popen(["target/release/cerebrum-worker", "serve", root],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
        assert frame()[0]["report"]["issue"] == "missing"
        root.mkdir()
        (root/"Later.md").write_text("[[Other]]")
        (root/"Other.md").write_text("")
        assert read(4) == bytes(4)
        meta, _, phase = frame()
        assert meta["links"] == [[0, 1]]
        assert "revision" not in meta and not phase, "first good scan is not a link edit"

    # Moving a parent may not emit a notification on the vault itself.
    drive = Path(folder)/"drive"
    root = drive/"vault"
    root.mkdir(parents=True)
    (root/"Before.md").touch()
    with subprocess.Popen(["target/release/cerebrum-worker", "serve", root],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
        assert frame()[0]["nodes"][0][0] == "Before"
        drive.rename(Path(folder)/"old-drive")
        assert read(4) == bytes(4)
        assert frame()[0]["report"]["issue"] == "missing"
        root.mkdir(parents=True)
        (root/"After.md").touch()
        assert read(4) == bytes(4)
        assert frame()[0]["nodes"][0][0] == "After"
        (root/"More.md").write_text("[[After]]")
        assert read(4) == bytes(4)
        assert frame()[0]["links"] == [[1, 0]]

    # Plasma's color editor should also recover while the panel stays open.
    with subprocess.Popen(["target/release/cerebrum-worker", "colors", root],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
        def count():
            assert select.select([worker.stdout], [], [], 5)[0], "color inspector timed out"
            return json.loads(worker.stdout.readline())["count"]

        worker.stdin.write(b"{}\n")
        worker.stdin.flush()
        assert count() == 2
        (root/"After.md").write_bytes(b"\xff")
        assert count() == -1
        (root/"After.md").write_text("")
        assert count() == 2
        root.rename(drive/"offline")
        assert count() == -1
        assert not select.select([worker.stdout], [], [], 1.3)[0], "duplicate offline status"
        (drive/"offline").rename(root)
        assert count() == 2

# Watch new and replaced folders, but never hidden ones.
with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    (root/"sub/deep").mkdir(parents=True)
    (root/".git/objects/ab").mkdir(parents=True)
    (root/"sub/deep/A.md").touch()
    with subprocess.Popen(["target/release/cerebrum-worker", "serve", root],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
        def titles():
            assert read(4) == bytes(4)
            return [node[0] for node in settled()[0]["nodes"]]

        def watches():
            fds = Path(f"/proc/{worker.pid}/fdinfo").iterdir()
            return sum(f.read_text().count("inotify wd:") for f in fds)

        frame()
        assert watches() == 3
        (root/"new/inner").mkdir(parents=True)
        (root/"new/inner/B.md").touch()
        assert titles() == ["B", "A"]
        assert watches() == 5
        (root/"new/inner/C.md").touch()
        assert titles() == ["B", "C", "A"]
        # The replacement takes the old path before the worker looks again.
        (root/"sub").rename(root/"renamed")
        (root/"sub/deep").mkdir(parents=True)
        (root/"sub/deep/D.md").touch()
        assert titles() == ["B", "C", "A", "D"]
        (root/"sub/deep/E.md").touch()
        assert titles() == ["B", "C", "A", "D", "E"]
        (root/"renamed/deep/F.md").touch()
        assert titles() == ["B", "C", "A", "F", "D", "E"]
        assert watches() == 7
        subprocess.run(["rm", "-r", root/"new"], check=True)
        assert titles() == ["A", "F", "D", "E"]
        assert watches() == 5

# With too few file watches, load the vault and rescan it at an interval.
# Containers may not allow the user namespace that lowers this limit safely.
for limit in ("max_inotify_watches", "max_inotify_instances"):
    setup = f"echo 2 > /proc/sys/user/{limit}" if "watches" in limit else f"echo 0 > /proc/sys/user/{limit}"
    if subprocess.run(["unshare", "-Ur", "sh", "-c", setup], stderr=subprocess.DEVNULL).returncode:
        print(f"Skipped the {limit} check: user namespaces are unavailable")
        continue
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        for i in range(4):
            (root/f"{i}").mkdir()
        (root/"0/A.md").write_text("[[B]]")
        (root/"1/B.md").touch()
        with subprocess.Popen(["unshare", "-Ur", "sh", "-c", setup + '; exec "$@"', "sh",
                               "target/release/cerebrum-worker", "serve", root],
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
            meta = frame()[0]
            assert meta["links"] == [[0, 1]]
            assert meta["report"]["polling"] and meta["report"]["issue"] is None
            (root/"3/C.md").touch()
            assert select.select([worker.stdout], [], [], 20)[0], "no rescan without file watches"
            assert read(4) == bytes(4)
            assert len(frame()[0]["nodes"]) == 3

print("Worker transitions, color updates, edit bursts, read recovery, vault replacement, folder and limited watches, idle wake and EOF passed")
