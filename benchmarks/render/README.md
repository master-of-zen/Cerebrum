# KDE rendering experiment

Run `./benchmarks/render/run.sh` from the repository root. This isolated
workspace keeps wgpu and Qt out of normal scanner builds. It requires Linux,
a working Vulkan driver, a GL-capable X11 or XWayland display, Qt 6 Quick
development files, pkg-config, a C++20 compiler, rustup with stable Rust,
and space for one 8.3 MB temporary file under `/dev/shm`.

The Rust driver generates the same moving spiral for every path. Each node
is a 4×4 square with three lines to neighboring nodes at index offsets
1, 2 and 52, wrapping at the end. The Qt C++ executable is an offscreen
test host. It does not load into Plasma. Both paths draw at 1920×1080.

- **positions** sends two floats per node through shared memory. Qt Quick
  builds two geometry batches and draws them with OpenGL.
- **gpu-only** uses Rust wgpu and Vulkan to draw the same geometry into a
  texture. This control omits delivery to Qt.
- **pixels** uses that same wgpu renderer and reads back RGBA pixels, writes
  them into shared memory, then uploads and draws the texture in Qt Quick.

Both host paths synchronize through pipes. The timer starts after the
positions are calculated and ends after GPU completion and the host reply.
The control waits for GPU completion only. Each case discards 20 warm-up
frames and reports the 50th and 95th percentiles of 120 sequential frames.
The host counts white and gray pixels after timing to catch empty frames.

This measures single-frame latency with a synchronization barrier. It
excludes force simulation, labels, effects, desktop composition, battery
usage, and real wallpaper scheduling. It does not test DMA-BUF or other
zero-copy sharing. Neither renderer is a finished wallpaper.

## Local results, 2026-12-14

Intel Graphics (ARL), Mesa 26.3.1, Qt 6.12.1, wgpu 26.0.1 on Arch Linux.
Values are the medians of the per-run percentiles across [five runs](results.csv)
in milliseconds. The desktop was active and absolute timings varied.

| Path | 1,000 nodes p50 | p95 | 10,000 nodes p50 | p95 |
| --- | ---: | ---: | ---: | ---: |
| Positions to Qt | 1.572 | 4.219 | 2.070 | 4.580 |
| wgpu alone | 1.594 | 4.344 | 1.599 | 4.484 |
| wgpu pixels to Qt | 8.014 | 11.840 | 7.508 | 11.729 |

At 10,000 nodes the positions payload was 80,000 bytes per frame. The full
texture was 8,294,400 bytes. Qt drawing positions had lower median latency
in every paired run. The isolated wgpu timings suggest that a different
way of passing the texture could change the result. Final frames had the
same number of white pixels and differed by one gray pixel in coverage.
