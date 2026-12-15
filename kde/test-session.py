"""Check real worker handoff, independent interaction and last-view cleanup."""
import json
import os
import select
import struct
import subprocess
import tempfile
import time
from pathlib import Path


class View:
    def __init__(self, root):
        self.process = subprocess.Popen(
            ["target/release/cerebrum-worker", "serve", root],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            env=dict(os.environ, XDG_STATE_HOME=str(root.parent/"state"),
                     XDG_CONFIG_HOME=str(root.parent/"config"),
                     XDG_CACHE_HOME=str(root.parent/"cache")),
        )

    def close(self):
        self.process.stdin.close()
        assert self.process.wait(timeout=3) == 0
        self.process.stdout.close()

    def read(self, size):
        out = bytearray()
        while len(out) < size:
            assert select.select([self.process.stdout], [], [], 5)[0], "worker timed out"
            chunk = os.read(self.process.stdout.fileno(), size - len(out))
            assert chunk, "worker exited early"
            out.extend(chunk)
        return out

    def frame(self, pointer=(-1, -1), down=0, camera=(0, 0, 1), galaxy=False):
        args = (900, 600, 0, *pointer, down, 0, *camera, .6, 1, 3, 100, 100, 100, 100, 0,
                int(galaxy))
        self.process.stdin.write((" ".join(map(str,args))+"\n").encode())
        self.process.stdin.flush()
        packet = self.read(struct.unpack("<I",self.read(4))[0])
        length, _, flags = struct.unpack_from("<IiI",packet)
        meta = json.loads(packet[12:12+length]) if length else {}
        points = list(struct.iter_unpack("<ff",packet[12+length:]))
        return meta, points, flags

    def settle(self):
        deadline = time.monotonic() + 5
        while True:
            _, points, flags = self.frame()
            if not flags:
                return points
            assert time.monotonic() < deadline
            time.sleep(.05)

    def change(self):
        assert self.read(4) == bytes(4)
        meta, _, flags = self.frame()
        assert flags and meta["revision"]
        return meta


with tempfile.TemporaryDirectory() as tmp:
    first, other = Path(tmp)/"one", Path(tmp)/"other"
    for directory in (first, other):
        directory.mkdir()
        for name, body in zip("ABCDE", ("[[B]]", "[[C]]", "", "[[E]]", "")):
            (directory/(name+".md")).write_text(body)
    views = []

    def open_view(path):
        view = View(path)
        views.append(view)
        return view

    try:
        wallpaper = open_view(first)
        assert not wallpaper.frame()[0].get("sharedLayout")
        baseline = wallpaper.settle()
        preview = open_view(first)
        meta, start, flags = preview.frame()
        assert meta["sharedLayout"] and start == baseline and not flags
        assert preview.frame(camera=(30,10,1.7))[1] != baseline
        assert wallpaper.frame()[1] == baseline
        preview.frame(baseline[0],1)
        preview.frame((580,178),1)
        moved = preview.settle()
        assert moved != baseline
        assert wallpaper.frame()[1] == baseline
        unrelated = open_view(other)
        assert not unrelated.frame()[0].get("sharedLayout")
        unrelated.close()
        wallpaper.close()
        # A second view can pass on its own settled coordinates after the first exits.
        reopened = open_view(first)
        meta, points, flags = reopened.frame()
        assert meta["sharedLayout"] and points == moved and not flags
        reopened.frame(points[1],1)
        reopened.frame((195,440),1)
        independent = reopened.settle()
        assert independent != moved and preview.frame()[1] == moved
        note = first/"A.md"
        note.write_text("[[B]] [[B]] [[C]] [[D]]")
        meta = preview.change()
        assert meta["transition"]["addedLinks"] == [1,2]
        # The new view can use the finished destination while the first
        # view is still animating. It must not replay old activity on open.
        during = open_view(first)
        meta, target, flags = during.frame()
        assert meta["sharedLayout"] and not flags and "revision" not in meta
        assert target == preview.settle()
        during.close()
        # Simulate a low frame cap that skipped the entire transition.
        assert reopened.read(4) == bytes(4)
        time.sleep(.95)
        meta, _, flags = reopened.frame()
        assert not flags and "transition" not in meta
        assert meta["addedLinks"] == [1,2] and meta["revision"] == 1
        note.write_text("[[B]]")
        for view in (preview, reopened):
            meta = view.change()
            assert meta["recalled"] and not meta["transition"]["addedLinks"]
        for view, expected in ((preview,moved), (reopened,independent)):
            assert view.settle() == expected
            view.close()
        fresh = open_view(first)
        meta, _, flags = fresh.frame()
        assert not meta.get("sharedLayout") and flags
        assert fresh.settle() == baseline
        # A moving wallpaper hands off the *latest* pose, then each view
        # moves independently. No peer needs to wait for Galaxy to stop.
        assert fresh.frame(galaxy=True) == ({}, baseline, 0)
        latest = baseline
        for _ in range(2):
            time.sleep(.1)
            meta, points, flags = fresh.frame(galaxy=True)
            assert not meta and not flags and points != latest
            latest = points
        peer = open_view(first)
        meta, points, flags = peer.frame()
        assert meta["sharedLayout"] and points == latest and not flags
        time.sleep(.1)
        assert fresh.frame(galaxy=True)[1] != latest
        assert peer.frame()[1] == latest
        peer.close()
        fresh.close()
        assert set(Path(tmp).iterdir()) == {first,other}
        for directory in (first,other):
            assert sorted(p.name for p in directory.iterdir()) == [c+".md" for c in "ABCDE"]
    finally:
        for view in views:
            if view.process.poll() is None:
                view.process.kill()
                view.process.wait()
print("Session handoff, Galaxy, private controls, same-group links, undo and last-view cleanup passed")
