# Cerebrum

Cerebrum is a Rust project for a configurable live wallpaper that visualizes
the connections in a local Obsidian vault. KDE Plasma 6 is the first target.
The KDE prototype includes a standalone preview, a Plasma wallpaper package,
and a Rust worker. It can display a 2D force-directed graph or a 3D constellation.

The default **Obsidian** look fits the entire graph on a dark background.
Thin gray links connect pale dots. Hubs grow with the number of links.
Zoom in to fade in titles, or hover over a note to see its title and neighbors.
After the initial layout settles, **Galaxy** gently turns the outer notes
around a quiet center. Choose **Settle** to leave an unchanged wallpaper idle.

## Preview on Linux

Build with stable Rust via rustup, a C++20 compiler, pkg-config, and Qt 6
Core, Quick, QML and Shader Tools (including `qsb`, provided by
`qt6-shadertools` on Arch Linux). The preview requires the Qt 6
QML runtime, Quick Controls, Quick Dialogs and hardware-accelerated Qt Quick.
Plasma integration needs Plasma 6, Kirigami and kpackagetool6.

Run from the project root. The first command uses the five-note sample.
The others read the chosen local folder.

```sh
./kde/preview.sh
./kde/preview.sh "$HOME/Notes"
./kde/preview.sh "$HOME/Notes" --3d
./kde/preview.sh "$HOME/Notes" --glide --no-labels
```

The preview leaves the desktop unchanged. Move the pointer to the bottom
edge to reveal the controls in the minimal view, or use the keyboard.

| Control | Action |
| --- | --- |
| 2 / 3 | Switch between 2D and 3D, retaining each camera's zoom |
| O | Open or close the Observatory and replay the latest new links |
| P | Open or close the preset editor |
| G | Open or close **Node colors** |
| M | Cycle Slow drift, Galaxy and Settle in 2D, or Slow orbit, Glide and Still in 3D |
| Space | Pause or resume motion and force simulation |
| Hover / drag a note | Highlight neighbors or pull the note and its connections |
| Drag empty space | Pan in 2D or rotate in 3D |
| Scroll / + / − | Zoom at the pointer with the wheel, or at the center with the keyboard |
| R | Reset the active camera and fit the whole graph in 2D |
| L / H | Toggle titles or switch between a pinned and hidden toolbar |
| Esc | Close the open panel, then the preview |

Slow orbit rotates around the graph. Glide moves in and out on a curved path.
Still leaves the camera under manual control. The preview accepts `--still`
for a stationary 3D start. The faint background stars are decorative. The
larger stars represent notes and the lines are their connections.

## Observatory and session memory

Open a second view of the same vault on Linux while the first is running.
If a matching layout is available, the new view starts from those note
positions. Each view fits the graph to its own screen. Dragging, panning,
zooming and rotating then affect only the view you're using. Both views
continue to follow the files in the vault.

Add a link between two notes and save the file. Each new directed connection
pulses once, including connections within a group. In 2D a point travels
from source to destination. In 3D the two stars brighten. Opening a vault,
editing prose or repeating an existing link causes no pulse. A link to a
missing note can pulse when its target first resolves.

Press **O** in the preview to see the note and link counts, how the layout
started, and up to four pairs of titles from the latest graph change.
**Replay pulse** highlights all the links added in that change. **L** and
`--no-labels` also hide titles in the panel. Switch off **Pulse new links**
in the Observatory or in Plasma settings to disable the effect separately
in each view. The preview switch lasts until you close it.

Undoing a vault edit can bring back the earlier layout. Each worker remembers
up to four recent graphs' positions in RAM, with a 2 MiB budget for coordinates.
It always keeps the newest layout, even if that alone exceeds the budget.
Closing the last view clears the session. Cerebrum writes no layout files
or activity history.

## Visual presets

Open **Presets** in the preview or the style panel in Plasma settings.
Switching views keeps your edits for each one while the preview is open.

| View | Default | Other looks |
| --- | --- | --- |
| 2D graph | Obsidian, gentle Galaxy motion | Graphite, cool accents and slow drift · Fieldwork, a light graph · Tidepool, a drifting teal graph |
| 3D constellation | Deep space, slow orbit | Rose nebula, a pink glide · Solar dust, a still amber sky |

1. Select a thumbnail or choose a style from **Personal**. The preview
   updates immediately. Click a swatch or type a six-digit hex color for
   the background, nodes, accent or links.
2. Adjust node size, link opacity, label count and size, motion, speed and the frame
   cap (1–60 fps). Zero labels hides titles. The 3D view allows up to seven
   labels. `--no-labels` hides titles for the entire preview without changing
   a preset's label count.
3. In 2D, open **Forces** to tune the layout. Each slider starts at 100%.
   **Center** draws notes inward. **Repulsion** spreads notes apart.
   **Attraction** controls the strength of the springs between linked notes.
   **Link distance** sets their preferred length. While you move a slider,
   the preview keeps its scale so you can see the effect on spacing. Click
   **Fit graph** or press **R** to frame all the notes again. The wallpaper
   automatically fits the layout. **Reset forces** keeps the rest of the
   style.

   Choose motion under **Appearance** or **Forces**. **Galaxy** stirs the
   layout clockwise, with the strongest push at the rim. **Speed** adjusts
   the rate. **Slow drift** gives each note a small independent motion.
   **Settle** stops automatic motion, waking for edits and interaction.
4. Choose **Node colors** to assign colors by folder, tag, property, link
   count or community. Leave it **Off** for the original appearance.
5. Enter a new name and click **Save**. **Revert** discards edits to the
   selected look. To replace or remove a personal preset, choose **Update**
   or **Delete** and confirm. Built-in looks are protected.

The preview starts with the defaults each time. Personal presets persist
in `$XDG_CONFIG_HOME/cerebrum/presets.json` (normally
`~/.config/cerebrum/presets.json`). The library is shared with Plasma.
It stores force settings, appearance, motion and color rules. Rules include
any paths, property names or other text you type. The selected vault,
interaction settings, link pulses, camera position and generated legend stay
out of this file. A preset name can be reused in the other view.

## Node colors

Press **G** in the preview or open **Node colors** in Cerebrum's Plasma
wallpaper settings. The same editor works in both 2D and 3D. To carry
your colors across, switch views and choose **Use 2D node colors** or
**Use 3D node colors**. Subsequent changes stay local to that view.

- **Off** keeps the original look and remembers your choices. This is
  the default for new installations and presets from 0.1.
- **Automatic** starts with **Top-level folder** and the **Soft** palette.
  Each folder name determines its color, so adding a folder leaves all
  other colors unchanged. Root notes keep the base node color. **Vivid**
  increases saturation and **Ink** gives stronger contrast on light backgrounds.
- **Groups** lets you pick a color for each query. Click **+ New group**,
  type the query, then click the swatch or enter a six-digit hex value.
  Use the arrows to change priority and the checkmark to toggle a group.
  The first enabled match wins. Counts reflect this order. Unmatched notes
  keep the base color.

Automatic can also use the first tag, a named YAML property (first nonempty
value for lists), a community of densely linked notes, or the number of
incoming and outgoing links. Link counts run from cool colors for isolated
notes to warm colors for hubs. Tag and property matching ignores case.
Tags in YAML come before inline tags. Notes without a matching value and
isolated notes in community mode keep the base color. Community membership
can change when you edit links.

The legend shows up to 120 categories by size, six at a time. Hiding labels
also hides category names. User-entered queries remain visible in the
editor. A change to a tag or property can recolor a settled graph without
moving it or replaying a link pulse.

### Group examples

The [sample vault](examples/vault) works with all of these queries.

| Query | Sample matches |
| --- | --- |
| `path:Sky/` | Orion and Sirius, including any notes in deeper subfolders |
| `file:"Star Chart"` | Star Chart |
| `tag:#space` | Orion and Sirius through nested YAML and inline tags |
| `[status:active]` or `[priority:>=3]` | Orion |
| `[status] -tag:#space/stars` | Orion |
| `links:0` | Moon |
| `(tag:#journal OR [status:draft])` | Observatory and Sirius |

Groups support a [subset of Obsidian search](https://obsidian.md/help/plugins/search).
Use spaces for AND, uppercase `OR` for alternatives, a leading minus to exclude
a term, and double quotes around paths containing spaces. Paths and filenames
match case-insensitive substrings. `#work` is short for `tag:#work` and also
matches `#work/active`. Property tests support presence, exact scalar or list
membership, `[status:null]`, `[status:active OR draft]`, and numeric comparisons.
`links:` is a Cerebrum extension. Body text search, regular expressions and
arbitrary Obsidian operators are outside this subset. Each view supports up
to 32 groups of 256 characters each.

## Install locally on Plasma 6

Build and register the package for the current user. Its native plugin and
Rust executable are built for the local system.

```sh
./kde/build.sh
kpackagetool6 -t Plasma/Wallpaper -i "$PWD/target/kde/io.github.master_of_zen.cerebrum"
```

For an existing installation, build first and use `-u` in place of
`-i`. Plasma loads the native renderer into the shell. Restart Plasma Shell
or sign out and back in to load the upgrade.

Choose **Cerebrum** in Desktop and Wallpaper settings. Browse to your vault
or leave the folder empty for the bundled sample. Toggle **3D constellation**
to select the view, choose or edit a style, and click **Apply**. In 2D,
the graph fits the area Plasma leaves free of desktop panels. Each desktop
keeps a separate copy of both views' settings. Updating or deleting a preset
in the library leaves the applied wallpaper unchanged. Select the updated
style and apply again to pick up changes. Hover starts off and dragging
and zooming are preview-only. Existing saved looks keep their appearance.
To turn on Galaxy without replacing your colors, select **Galaxy** under
**2D style → Forces** and click **Apply**.

To uninstall, first switch to another wallpaper, then run

```sh
kpackagetool6 -t Plasma/Wallpaper -r io.github.master_of_zen.cerebrum
```

## Try the scanner

From the repository root with stable Rust installed, run

```sh
cargo +stable run --locked -p cerebrum-worker -- scan examples/vault
```

The [sample vault](examples/vault) has five notes, five directed links, and
zero unresolved or ambiguous references. Moon has no links. To scan your own
vault, replace `examples/vault` with the quoted path to its root directory.
No Obsidian installation or plugin is needed.

The scanner prints only counts on success. The wallpaper worker reads files
locally and sends note titles, links, positions and optional color data to
its Qt host over a private process pipe. Neither mode writes to the vault
or uses the network. Filesystem errors can include paths. Use a trusted
local directory.

## How the graph works

- [cerebrum-core](crates/cerebrum-core/src/lib.rs) recursively indexes visible
  `.md` files, including isolated notes. It skips dot-prefixed entries and
  symbolic links. A read failure or invalid UTF-8 fails the scan.
- Paths are relative to the vault. The scanner keeps one note body in memory
  at a time. A snapshot contains paths, directed edges, and reference counts.
  Paths identify notes across scans. Numeric indices can change.
- The [resolver](crates/cerebrum-core/src/links.rs) supports common
  [Obsidian internal links](https://help.obsidian.md/links), including
  `[[Note|label]]`, `![[Note#section]]`, and `[label](My%20Note.md)`.
  It ignores self-links and collapses repeated edges in each direction.
  Missing and ambiguous references are counted per occurrence.
- Matching uses lowercase names. A bare wikilink must have a unique match.
  Explicit folder paths start at the vault root. Use `./` or `../` for
  relative paths. Bare Markdown links prefer the source folder.
- The link resolver skips YAML properties and frontmatter aliases. It uses
  a fixed list of common media extensions. Tags and attachments do not create
  nodes. The [color index](crates/cerebrum-core/src/metadata.rs) reads
  top-level YAML values and inline tags during the same Markdown pass.
  Invalid YAML leaves the rest of the note available for links and tags.

## Live layout

Related notes start near one another. The [Rust solver](crates/cerebrum-core/src/forces.rs)
balances repulsion, link springs and a pull toward the center. A Barnes–Hut
quadtree approximates the repulsion of distant groups while nearby notes
interact directly. Simulation steps run at a fixed time interval and cool
after startup, dragging or a change to the forces. The 2D view fits a circle
so turning the graph does not change its scale.

Galaxy then applies a tangential push in graph space. Angular speed grows
with the square of the distance from the center, measured relative to the
outermost note. At 100% speed the worker predicts four poses per second,
using the existing springs and repulsion to keep the groups together.
It interpolates between poses at the selected frame rate. A second view
can take its starting positions from this moving layout.

During a refresh, existing notes stay loosely anchored to their last
positions. New notes start near a retained
neighbor when one exists. The path also determines a note’s drift phase,
so adding an earlier filename preserves the motion of later notes.

The worker groups filesystem events for 250 ms and computes the next graph
on a separate thread. A change to notes or links starts a 900 ms transition
in both views. Removed notes shrink, links fade, and the current camera
continues to track the graph. A rename counts as removal and addition.
Unchanged topology skips the transition. The preview and wallpaper return
to idle after the change if automatic motion is off. A low frame cap
also limits the number of intermediate frames.
The 1.65-second pulse runs locally at the selected frame cap. Replaying it
needs no rescan or extra position requests.

## Architecture

[cerebrum-core](crates/cerebrum-core/src/scene.rs) computes layout,
perspective, hit testing, and drag response. Each running wallpaper or
preview starts its own [Rust worker](crates/cerebrum-worker/src/serve.rs).
It watches the vault and rescans on changes, retaining the previous graph
on a failed refresh. It sends topology only when needed and sleeps between
requests and filesystem events.

On Linux a [one-time layout handoff](crates/cerebrum-worker/src/session.rs)
uses abstract Unix sockets. Both workers check the peer's user ID. The vault's
canonical path selects a hashed socket name, and a digest of note paths and
directed links identifies the graph. The response carries coordinates and
the force values used to compute them. Titles, note content, cameras and undo
history stay out of this exchange. Without a matching live worker the view
computes its own layout. Other platforms use only the local memory cache.

The [Rust color engine](crates/cerebrum-core/src/coloring) evaluates rules
when the settings or indexed data change. Frames reuse the last assigned
colors. The Plasma settings editor requests counts and an optional legend
from a separate worker only while editing active colors. It needs no layout
or animation loop.

The [Qt Quick bridge](kde/bridge.cpp) draws geometry and star sprites.
The [2D renderer](kde/flat.h) batches links and dots together. Its shaders
antialias circles and keep links one physical pixel wide on scaled screens.
The [3D shader](kde/shaders/stars.frag) tints each star and halo in a shared batch.
QML handles desktop settings, animation timing, camera controls, and input.
The bridge runs inside Plasma, so only worker failures are isolated.
The [rendering experiment](benchmarks/render/README.md) compares positions
and pixel delivery on a synthetic graph. Its timings exclude the final
star effects, labels, and desktop composition.

Android, macOS, and iOS are future hosts. The planned portable rendering
option is [wgpu](https://wgpu.rs/doc/wgpu_types/backend/struct.Backends.html)
on native surfaces. The proposed iOS experience is an interactive app with
still or [Live Photo export](https://support.apple.com/en-ae/120734).

## Checks

```sh
cargo +stable fmt --all --check
cargo +stable clippy --workspace --all-targets --locked -- -D warnings
cargo +stable test --workspace --locked
```

Run `./kde/test.sh` for Qt interaction, presets, coloring, settings, worker refresh,
pulse rendering, undo and Linux layout handoff checks. These additionally
use Xvfb, xauth, Qt Test and Python 3. Tests that edit notes or presets
use temporary directories.
The refresh test intentionally inserts an invalid note to check recovery.
