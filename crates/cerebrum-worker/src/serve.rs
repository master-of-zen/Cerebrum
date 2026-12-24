use crate::session::{self, Key, Memory};
use cerebrum_core::{
    NoteMetadata,
    coloring::{Coloring, Mode, Paint},
    forces::Forces,
    load_indexed_vault,
    scene::{Scene, Transition},
};
use notify::{
    Config, ErrorKind, EventKind, RecommendedWatcher, RecursiveMode, Watcher, event::ModifyKind,
};
use serde_json::json;
use std::{
    collections::HashSet,
    io::{self, BufRead, Write},
    path::{Path, PathBuf},
    sync::{Arc, mpsc},
    thread,
    time::{Duration, Instant},
};

enum Message {
    Frame(String),
    /// Paths that appeared, vanished or moved can change the watched folders.
    Change {
        reset_watch: bool,
        moved: Vec<PathBuf>,
    },
    Loaded(io::Result<Refresh>),
    Exit,
}

struct Refresh {
    metadata: Vec<NoteMetadata>,
    layout: Option<Box<NewLayout>>,
    unresolved: usize,
    ambiguous: usize,
}

struct NewLayout {
    scene: Scene,
    id: Key,
    recalled: bool,
}

fn refresh(root: &Path, previous: Option<&Scene>, memory: &Memory) -> io::Result<Refresh> {
    let (graph, metadata) = load_indexed_vault(root)?;
    let (unresolved, ambiguous) = (graph.unresolved, graph.ambiguous);
    let changed =
        previous.is_none_or(|old| graph.notes != old.graph.notes || graph.links != old.graph.links);
    let layout = changed.then(|| {
        let id = session::key(&graph);
        let saved = if previous.is_some() {
            memory.recall(id)
        } else {
            memory.join(root, id, graph.notes.len()).map(Arc::new)
        };
        Box::new(NewLayout {
            scene: Scene::with_layout(graph, previous, saved.as_deref()),
            id,
            recalled: saved.is_some(),
        })
    });
    Ok(Refresh {
        metadata,
        layout,
        unresolved,
        ambiguous,
    })
}

#[derive(Default, serde::Deserialize)]
#[serde(default, deny_unknown_fields)]
struct DisplayRequest {
    setting: Coloring,
    legend: bool,
    paths: bool,
}

#[derive(Default)]
struct Colors {
    metadata: Vec<NoteMetadata>,
    request: DisplayRequest,
    paint: Paint,
    changed: bool,
}

impl Colors {
    fn update(&mut self, scene: &Scene) {
        let next = self.request.setting.paint(
            &scene.graph,
            &self.metadata,
            &scene.degrees,
            self.request.legend,
        );
        if next != self.paint {
            self.paint = next;
            self.changed = true;
        }
    }
}

#[derive(Default)]
struct Changes {
    paths: bool,
    shared: bool,
    recalled: bool,
    revision: u32,
    added: Vec<usize>,
    removed_colors: Vec<Option<u32>>,
    issue: Option<ReadIssue>,
    sources: Vec<(usize, usize, usize)>,
    report_changed: bool,
    polling: bool,
}

// Reuse the graph's note indices. Don't include paths, note text or the
// contents of unresolved links in the report.
fn sources(metadata: &[NoteMetadata]) -> Vec<(usize, usize, usize)> {
    metadata
        .iter()
        .enumerate()
        .filter(|(_, note)| note.unresolved > 0 || note.ambiguous > 0)
        .map(|(i, note)| (i, note.unresolved, note.ambiguous))
        .collect()
}

#[derive(PartialEq, Eq)]
struct ReadIssue {
    code: &'static str,
    note: Option<String>,
}

impl From<io::Error> for ReadIssue {
    fn from(error: io::Error) -> Self {
        let code = match error.kind() {
            io::ErrorKind::InvalidData => "encoding",
            io::ErrorKind::PermissionDenied => "permission",
            io::ErrorKind::NotFound => "missing",
            _ => "read",
        };
        Self {
            code,
            note: cerebrum_core::unreadable_note(&error).map(str::to_owned),
        }
    }
}

struct Inputs {
    root: PathBuf,
    // None if the desktop session has used up its inotify instances.
    watcher: Option<RecommendedWatcher>,
    watched: Option<std::fs::Metadata>,
    check_at: Instant,
    /// Watched one by one, since a recursive watch would include hidden trees.
    folders: HashSet<PathBuf>,
    stale: bool,
    /// Without enough file watches, rescan at an interval instead.
    poll_at: Option<Instant>,
    events: mpsc::Sender<Message>,
    rx: mpsc::Receiver<Message>,
}

fn inputs(root: &Path) -> io::Result<Inputs> {
    if root.symlink_metadata().is_ok_and(|meta| !meta.is_dir()) {
        return Err(io::Error::other("invalid vault directory"));
    }
    let (tx, rx) = mpsc::channel();
    let fs_tx = tx.clone();
    let root = std::path::absolute(root)?;
    let watched = root.clone();
    let watcher = RecommendedWatcher::new(
        move |event: notify::Result<notify::Event>| {
            let (reset_watch, moved) = match event {
                Ok(e) => {
                    if matches!(e.kind, EventKind::Access(_))
                        || (!e.paths.is_empty()
                            && e.paths.iter().all(|path| {
                                path.strip_prefix(&watched).is_ok_and(|relative| {
                                    relative.components().any(|part| {
                                        part.as_os_str().as_encoded_bytes().starts_with(b".")
                                    })
                                })
                            }))
                    {
                        return;
                    }
                    // A watch follows the old directory across a rename, even
                    // if a replacement is in place by the time we rescan.
                    let gone = matches!(
                        e.kind,
                        EventKind::Remove(_) | EventKind::Modify(ModifyKind::Name(_))
                    );
                    let reset = e.need_rescan() || (gone && e.paths.contains(&watched));
                    let moved = gone || matches!(e.kind, EventKind::Create(_));
                    (reset, if moved { e.paths } else { Vec::new() })
                }
                Err(_) => (true, Vec::new()),
            };
            let _ = fs_tx.send(Message::Change { reset_watch, moved });
        },
        Config::default().with_follow_symlinks(false),
    )
    .ok();
    let events = tx.clone();
    thread::spawn(move || {
        for line in io::stdin().lock().lines().map_while(Result::ok) {
            if tx.send(Message::Frame(line)).is_err() {
                return;
            }
        }
        let _ = tx.send(Message::Exit);
    });
    Ok(Inputs {
        root,
        watcher,
        watched: None,
        check_at: Instant::now(),
        folders: HashSet::new(),
        stale: true,
        poll_at: None,
        events,
        rx,
    })
}

impl Inputs {
    const CHECK_INTERVAL: Duration = Duration::from_secs(2);
    const POLL_INTERVAL: Duration = Duration::from_secs(15);

    fn unwatch(&mut self) {
        for folder in self.folders.drain() {
            if let Some(watcher) = &mut self.watcher {
                let _ = watcher.unwatch(&folder);
            }
        }
    }

    fn detach(&mut self) {
        self.unwatch();
        self.watched = None;
        self.stale = true;
        self.poll_at = None;
    }

    fn changed(&mut self, reset_watch: bool, moved: &[PathBuf]) {
        if reset_watch {
            self.detach();
        }
        for path in moved {
            // The watcher drops a folder that moved, along with its contents.
            // Forget them so a replacement at the same path is watched again.
            if self.folders.contains(path) {
                self.folders.retain(|folder| !folder.starts_with(path));
                self.stale = true;
            }
            self.stale |= path.is_dir();
        }
    }

    /// Call before reading, so an edit during the scan still sends an event.
    fn watch_folders(&mut self) -> io::Result<()> {
        let Some(watcher) = &mut self.watcher else {
            self.poll_at = Some(Instant::now() + Self::POLL_INTERVAL);
            return Ok(());
        };
        let mut current = HashSet::new();
        for folder in cerebrum_core::folders(&self.root) {
            let folder = folder?;
            if !self.folders.contains(&folder) {
                match watcher.watch(&folder, RecursiveMode::NonRecursive) {
                    Ok(()) => {
                        self.folders.insert(folder.clone());
                    }
                    Err(error) => match error.kind {
                        ErrorKind::MaxFilesWatch => {
                            // Return the partial set for other programs to use.
                            self.unwatch();
                            self.poll_at = Some(Instant::now() + Self::POLL_INTERVAL);
                            return Ok(());
                        }
                        // Removed since it was listed. Its parent reports that.
                        ErrorKind::PathNotFound if folder != self.root => continue,
                        ErrorKind::Io(error) => return Err(error),
                        _ => return Err(io::Error::other(error)),
                    },
                }
            }
            current.insert(folder);
        }
        self.folders.retain(|folder| {
            let keep = current.contains(folder);
            if !keep {
                let _ = watcher.unwatch(folder);
            }
            keep
        });
        Ok(())
    }

    fn attach(&mut self) -> io::Result<()> {
        if self.watched.is_none() {
            let directory = self.root.symlink_metadata()?;
            if !directory.is_dir() {
                return Err(io::Error::other("invalid vault directory"));
            }
            self.watched = Some(directory);
            self.check_at = Instant::now() + Self::CHECK_INTERVAL;
        }
        if self.stale && self.poll_at.is_none() {
            if let Err(error) = self.watch_folders() {
                self.detach();
                return Err(error);
            }
            self.stale = false;
        }
        Ok(())
    }

    // A wallpaper has no Retry button. Retry attachment without repeatedly
    // cloning the last good graph or watching anything outside the vault.
    fn reconnect_at(&self) -> Option<Instant> {
        self.watched
            .is_none()
            .then(|| Instant::now() + Duration::from_secs(1))
    }

    fn next(&mut self, deadline: Option<Instant>) -> Option<Message> {
        loop {
            let check = self.watched.as_ref().map(|_| self.check_at);
            let Some(wake) = deadline.into_iter().chain(check).chain(self.poll_at).min() else {
                return self.rx.recv().ok();
            };
            let now = Instant::now();
            if wake > now
                && let Ok(message) = self.rx.recv_timeout(wake - now)
            {
                return Some(message);
            }
            if Some(wake) == deadline {
                return None;
            }
            if Some(wake) == self.poll_at {
                self.poll_at = Some(Instant::now() + Self::POLL_INTERVAL);
                return Some(Message::Change {
                    reset_watch: false,
                    moved: Vec::new(),
                });
            }
            // Moving a parent or remounting a drive can leave an inotify
            // watch attached to the old tree with no event on the vault.
            // Check one directory entry, without enumerating any notes.
            self.check_at = Instant::now() + Self::CHECK_INTERVAL;
            let same = self.root.symlink_metadata().is_ok_and(|current| {
                #[cfg(unix)]
                if let Some(old) = &self.watched {
                    use std::os::unix::fs::MetadataExt;
                    return current.is_dir()
                        && current.dev() == old.dev()
                        && current.ino() == old.ino();
                }
                current.is_dir()
            });
            if !same {
                return Some(Message::Change {
                    reset_watch: true,
                    moved: Vec::new(),
                });
            }
        }
    }
}

/// The settings panel needs counts, not a simulation or a list of notes.
/// Reuse a single read-only index for successive queries until the panel closes.
pub fn inspect(root: PathBuf) -> io::Result<()> {
    let mut inputs = inputs(&root)?;
    let mut index = None;
    let mut deadline = None;
    let mut request = DisplayRequest::default();
    let mut out = io::BufWriter::new(io::stdout().lock());
    loop {
        // Always answer an explicit request. While reconnecting, tell the
        // panel only once when the last usable index becomes unavailable.
        let report_failure = match inputs.next(deadline) {
            Some(Message::Exit) => return Ok(()),
            Some(Message::Change { reset_watch, moved }) => {
                inputs.changed(reset_watch, &moved);
                deadline.get_or_insert_with(|| Instant::now() + Duration::from_millis(250));
                continue;
            }
            Some(Message::Frame(line)) => {
                request = serde_json::from_str(&line).map_err(io::Error::other)?;
                true
            }
            Some(Message::Loaded(_)) => unreachable!(),
            None => {
                deadline = None;
                index.take().is_some()
            }
        };
        if index.is_none() {
            let Ok((graph, metadata)) = inputs.attach().and_then(|_| load_indexed_vault(&root))
            else {
                deadline = inputs.reconnect_at();
                if report_failure {
                    writeln!(out, "{{\"count\":-1}}")?;
                    out.flush()?;
                }
                continue;
            };
            let mut degrees = vec![0; graph.notes.len()];
            for &(a, b) in &graph.links {
                degrees[a] += 1;
                degrees[b] += 1;
            }
            index = Some((graph, metadata, degrees));
        }
        let (graph, metadata, degrees) = index.as_ref().unwrap();
        let paint = request
            .setting
            .paint(graph, metadata, degrees, request.legend);
        serde_json::to_writer(
            &mut out,
            &json!({"count":graph.notes.len(),"stats":paint.stats}),
        )?;
        out.write_all(b"\n")?;
        out.flush()?;
    }
}

pub fn run(root: PathBuf) -> io::Result<()> {
    let mut inputs = inputs(&root)?;
    let mut changes = Changes::default();
    // A watchable folder can contain a temporarily unreadable note. Keep the
    // watcher alive so fixing it also recovers an already applied wallpaper.
    let memory = Memory::default();
    let first = inputs.attach().and_then(|_| refresh(&root, None, &memory));
    let mut initialized = first.is_ok();
    let (mut scene, mut layout_id, metadata) = match first {
        Ok(first) => {
            let initial = first.layout.expect("initial scan builds a layout");
            changes.shared = initial.recalled;
            (initial.scene, initial.id, first.metadata)
        }
        Err(error) => {
            changes.issue = Some(error.into());
            let graph = Default::default();
            let id = session::key(&graph);
            (Scene::new(graph, None), id, Vec::new())
        }
    };
    changes.sources = sources(&metadata);
    changes.polling = inputs.poll_at.is_some();
    let mut colors = Colors {
        metadata,
        ..Default::default()
    };
    let mut layout_dirty = initialized;
    let mut topology = true;
    let mut last_step = Instant::now();
    let mut stirring = false;
    let mut accumulator = 0f32;
    let mut loading = false;
    let mut dirty = false;
    let mut retry = false;
    let mut animation: Option<(Transition, Instant)> = None;
    const DURATION: Duration = Duration::from_millis(900);
    let mut deadline = inputs.reconnect_at();
    let mut out = io::BufWriter::new(io::stdout().lock());
    loop {
        match inputs.next(deadline) {
            Some(Message::Exit) => return Ok(()),
            Some(Message::Frame(line)) if line == "rescan" => {
                // An explicit retry also checks if file watches are available.
                if inputs.poll_at.is_some()
                    || changes.issue.as_ref().is_some_and(|e| e.code == "missing")
                {
                    inputs.detach();
                }
                retry = true;
                dirty = true;
                if !loading {
                    deadline = Some(Instant::now());
                }
            }
            Some(Message::Change { reset_watch, moved }) => {
                inputs.changed(reset_watch, &moved);
                dirty = true;
                if !loading {
                    deadline.get_or_insert_with(|| Instant::now() + Duration::from_millis(250));
                }
            }
            None => {
                deadline = None;
                // Serialize refresh jobs, coalescing saves during a transition.
                if let Some((_, start)) = &animation
                    && start.elapsed() < DURATION
                {
                    deadline = Some(*start + DURATION);
                    continue;
                }
                dirty = false;
                loading = true;
                if let Err(error) = inputs.attach() {
                    let _ = inputs.events.send(Message::Loaded(Err(error)));
                    continue;
                }
                let root = root.clone();
                let previous = initialized.then(|| scene.clone());
                let sender = inputs.events.clone();
                let local = memory.clone();
                thread::spawn(move || {
                    let next = refresh(&root, previous.as_ref(), &local);
                    let _ = sender.send(Message::Loaded(next));
                });
            }
            Some(Message::Loaded(result)) => {
                loading = false;
                if dirty {
                    deadline = Some(Instant::now() + Duration::from_millis(250));
                } else {
                    deadline = inputs.reconnect_at();
                }
                // A manual retry always gets a result, even if the same
                // problem persists. Ordinary identical saves remain quiet.
                let requested = !dirty && std::mem::take(&mut retry);
                let refresh = match result {
                    Ok(refresh) => refresh,
                    Err(error) => {
                        let reason = ReadIssue::from(error);
                        if requested || changes.issue.as_ref() != Some(&reason) {
                            changes.issue = Some(reason);
                            changes.report_changed = true;
                            out.write_all(&0u32.to_le_bytes())?;
                            out.flush()?;
                        }
                        continue;
                    }
                };
                let next_sources = sources(&refresh.metadata);
                let polling = inputs.poll_at.is_some();
                changes.report_changed |= changes.issue.take().is_some()
                    || requested
                    || changes.sources != next_sources
                    || changes.polling != polling;
                changes.polling = polling;
                changes.sources = next_sources;
                scene.graph.unresolved = refresh.unresolved;
                scene.graph.ambiguous = refresh.ambiguous;
                let attributes_changed = colors.metadata != refresh.metadata;
                colors.metadata = refresh.metadata;
                let layout_changed = refresh.layout.is_some();
                if let Some(next) = refresh.layout {
                    layout_id = next.id;
                    layout_dirty = true;
                    let old = std::mem::replace(&mut scene, next.scene);
                    if initialized {
                        let transition = Transition::new(old, &mut scene);
                        // A disappearing note no longer has an entry in the new
                        // index. Retain its last tint while the old dot shrinks.
                        changes.removed_colors.clear();
                        if !colors.paint.colors.is_empty() {
                            changes
                                .removed_colors
                                .extend(transition.removed.iter().map(|&i| colors.paint.colors[i]));
                        }
                        changes.recalled = next.recalled;
                        changes.revision = changes.revision.wrapping_add(1);
                        changes.added.clone_from(&transition.added_links);
                        animation = Some((transition, Instant::now()));
                    } else {
                        // The first readable snapshot is a baseline, even if
                        // startup failed. None of its links are new activity.
                        initialized = true;
                        changes.shared = next.recalled;
                    }
                    topology = true;
                }
                if attributes_changed || layout_changed {
                    colors.update(&scene);
                }
                if layout_changed || colors.changed || changes.report_changed {
                    // Wake the host even if the camera has settled to idle.
                    out.write_all(&0u32.to_le_bytes())?;
                    out.flush()?;
                }
            }
            Some(Message::Frame(line)) => {
                // A color command is sent just before the next frame request.
                // The regular numeric frame format never includes rule text.
                if let Some(request) = line.strip_prefix("colors ") {
                    colors.request = serde_json::from_str(request).unwrap_or_default();
                    if changes.paths != colors.request.paths {
                        changes.paths = colors.request.paths;
                        topology = true;
                    }
                    colors.update(&scene);
                    continue;
                }
                let args: Vec<_> = line
                    .split_whitespace()
                    .map(str::parse::<f32>)
                    .collect::<Result<_, _>>()
                    .map_err(|_| io::Error::other("invalid frame request"))?;
                let Some((&[w, h, t, x, y, down, spatial, yaw, pitch, zoom], extra)) =
                    args.split_first_chunk::<10>()
                else {
                    return Err(io::Error::other("invalid frame request"));
                };
                if !args.iter().all(|v| v.is_finite()) || !(0.1..=32.).contains(&zoom) {
                    return Err(io::Error::other("invalid coordinates"));
                }
                let camera =
                    (spatial > 0.).then_some(cerebrum_core::space::Camera { yaw, pitch, zoom });
                // Both flags were added after the original frame format.
                let (extra, hold_scale, galaxy) = match extra {
                    [options @ .., hold, galaxy] if options.len() == 7 => {
                        (options, *hold > 0., *galaxy > 0.)
                    }
                    [options @ .., hold] if options.len() == 7 => (options, *hold > 0., false),
                    _ => (extra, false, false),
                };
                let (scale, minimal, speed, forces) = match *extra {
                    [] => (1., false, 0., Forces::default()),
                    [scale] => (scale, false, 0., Forces::default()),
                    [scale, minimal, speed, center, repel, link, distance] => (
                        scale,
                        minimal > 0. && camera.is_none(),
                        speed,
                        Forces {
                            center: center as u16,
                            repel: repel as u16,
                            link: link as u16,
                            distance: distance as u16,
                        },
                    ),
                    _ => return Err(io::Error::other("invalid graph options")),
                };
                if !(0.01..=256.).contains(&scale)
                    || !(0.0..=3.).contains(&speed)
                    || !forces.valid()
                {
                    return Err(io::Error::other("invalid graph settings"));
                }
                scene.node_scale = scale;
                scene.hold_scale(hold_scale);
                if scene.flat.minimal != minimal {
                    scene.flat.minimal = minimal;
                    topology = true;
                }
                if camera.is_none() {
                    scene.flat.pan = [yaw, pitch].into();
                    scene.flat.zoom = zoom;
                }
                let now = Instant::now();
                let elapsed = (now - last_step).as_secs_f32();
                // Integrate in fixed ticks, with bounded catch-up after suspend.
                let live = camera.is_none() && speed > 0.;
                if live {
                    accumulator += elapsed.min(0.1) * 48. * speed;
                }
                last_step = now;
                let ticks = accumulator as u16;
                accumulator -= ticks as f32;
                scene.advance(forces, ticks, live);
                // Don't charge a new view or a resumed view for time spent
                // stopped. Allow the full interval at a one-frame-per-second cap.
                let moving = live && galaxy && down <= 0. && scene.at_rest();
                if stirring && moving {
                    layout_dirty |= scene.stir(elapsed.min(1.) * speed);
                }
                stirring = moving;
                let pointer = (x >= 0. && y >= 0.).then_some([x, y]);
                if animation
                    .as_ref()
                    .is_some_and(|(_, start)| start.elapsed() >= DURATION)
                {
                    animation = None;
                    changes.removed_colors = Vec::new();
                    topology = true;
                }
                let tween = if let Some((transition, start)) = &mut animation {
                    let progress = transition.project(
                        &mut scene,
                        [w, h],
                        t,
                        camera,
                        start.elapsed().as_secs_f32() / DURATION.as_secs_f32(),
                    );
                    scene.interact([w, h], pointer, down > 0.);
                    Some((&*transition, progress))
                } else {
                    scene.frame([w, h], t, pointer, down > 0., camera);
                    None
                };
                if !scene.at_rest() {
                    layout_dirty = true;
                } else if layout_dirty {
                    // A transition interpolates screen positions only. Its
                    // destination anchors are ready for a newly opened view.
                    memory.snapshot(layout_id, &scene);
                    layout_dirty = false;
                }
                send(
                    &mut out,
                    &scene,
                    topology,
                    camera.is_some(),
                    tween,
                    &changes,
                    (colors.changed || (topology && colors.request.setting.mode != Mode::Off))
                        .then_some(&colors.paint),
                )?;
                topology = false;
                colors.changed = false;
                changes.report_changed = false;
            }
        }
    }
}

// LE length, metadata length, focus, flags, optional JSON, (x,y[,scale]) f32.
// Flag bit 0 selects 3D. Bits 1..10 encode a transition (0 or 1..1001).
// Bit 11 requests further physics frames until the graph has settled.
// Transient points and links occupy the tail of their arrays.
fn send(
    out: &mut impl Write,
    scene: &Scene,
    topology: bool,
    spatial: bool,
    tween: Option<(&Transition, f32)>,
    changes: &Changes,
    paint: Option<&Paint>,
) -> io::Result<()> {
    let mut meta = Vec::new();
    let mut packet = json!({});
    if changes.report_changed
        || (topology
            && (changes.issue.is_some()
                || changes.polling
                || scene.graph.unresolved > 0
                || scene.graph.ambiguous > 0))
    {
        packet["report"] = json!({
            "unresolved":scene.graph.unresolved, "ambiguous":scene.graph.ambiguous,
            "issue":changes.issue.as_ref().map(|e| e.code), "sources":changes.sources
        });
        if changes.polling {
            packet["report"]["polling"] = true.into();
        }
        if changes.paths
            && let Some(note) = changes.issue.as_ref().and_then(|e| e.note.as_ref())
        {
            packet["unreadableNote"] = json!(note);
        }
    }
    if let Some(paint) = paint {
        packet["paint"] = json!(paint);
    }
    if topology {
        // Only a preview with visible names requests vault-relative filenames.
        // The wallpaper and private previews continue to receive short titles.
        if changes.paths {
            packet["paths"] = true.into();
        }
        let nodes: Vec<_> = scene
            .graph
            .notes
            .iter()
            .enumerate()
            .map(|(i, name)| {
                let title = if changes.paths {
                    name.as_str()
                } else {
                    let file = name.rsplit('/').next().unwrap();
                    &file[..file.len() - 3]
                };
                json!([title, scene.radius(i), scene.degrees[i]])
            })
            .collect();
        packet["nodes"] = json!(nodes);
        packet["links"] = json!(scene.graph.links);
        if changes.shared {
            packet["sharedLayout"] = true.into();
        }
        if changes.revision != 0 {
            packet["revision"] = changes.revision.into();
            packet["recalled"] = changes.recalled.into();
            // A very low frame cap can skip the entire transition. Keep the
            // last additions available to the local renderer until the next edit.
            if tween.is_none() {
                packet["addedLinks"] = json!(changes.added);
            }
        }
        if let Some((transition, _)) = tween {
            let radii: Vec<_> = transition
                .previous
                .iter()
                .map(|id| id.map_or(0., |j| transition.old.radius(j)))
                .collect();
            let removed: Vec<_> = transition
                .removed
                .iter()
                .map(|&j| json!(["", transition.old.radius(j), transition.old.degrees[j]]))
                .collect();
            packet["transition"] = json!({"radii":radii,"removed":removed,
                "addedLinks":transition.added_links,"removedLinks":transition.removed_links});
            if !changes.removed_colors.is_empty() {
                packet["transition"]["removedColors"] = json!(changes.removed_colors);
            }
        }
    }
    // Counts, read errors and property-only edits need no new topology.
    if topology || paint.is_some() || changes.report_changed {
        serde_json::to_writer(&mut meta, &packet)?;
    }
    let count = scene.positions.len() + tween.map_or(0, |(tr, _)| tr.removed.len());
    let flags = u32::from(spatial)
        | (u32::from(scene.settling()) << 11)
        | (tween.map_or(0, |(_, t)| 1 + (t * 1000.) as u32) << 1);
    let size = u32::try_from(12 + meta.len() + count * if spatial { 12 } else { 8 })
        .map_err(io::Error::other)?;
    out.write_all(&size.to_le_bytes())?;
    out.write_all(&(meta.len() as u32).to_le_bytes())?;
    out.write_all(&scene.focus.map_or(-1, |i| i as i32).to_le_bytes())?;
    out.write_all(&flags.to_le_bytes())?;
    out.write_all(&meta)?;
    let mut write_point = |layout: &Scene, i: usize| -> io::Result<()> {
        let p = layout.positions[i];
        out.write_all(&p.x.to_le_bytes())?;
        out.write_all(&p.y.to_le_bytes())?;
        if spatial {
            out.write_all(&layout.depth[i].to_le_bytes())?;
        }
        Ok(())
    };
    for i in 0..scene.positions.len() {
        write_point(scene, i)?;
    }
    if let Some((tr, _)) = tween {
        for &i in &tr.removed {
            write_point(&tr.old, i)?;
        }
    }
    out.flush()
}
