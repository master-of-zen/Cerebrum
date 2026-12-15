use crate::session::{self, Key, Memory};
use cerebrum_core::{
    NoteMetadata,
    coloring::{Coloring, Mode, Paint},
    forces::Forces,
    load_indexed_vault,
    scene::{Scene, Transition},
};
use notify::{Config, EventKind, RecommendedWatcher, RecursiveMode, Watcher};
use serde_json::json;
use std::{
    io::{self, BufRead, Write},
    path::{Path, PathBuf},
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};

enum Message {
    Frame(String),
    Change,
    Loaded(Result<Refresh, io::ErrorKind>),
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

#[derive(Default, serde::Deserialize)]
#[serde(default, deny_unknown_fields)]
struct ColorRequest {
    setting: Coloring,
    legend: bool,
}

#[derive(Default)]
struct Colors {
    metadata: Vec<NoteMetadata>,
    request: ColorRequest,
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
    shared: bool,
    recalled: bool,
    revision: u32,
    added: Vec<usize>,
    removed_colors: Vec<Option<u32>>,
    issue: Option<&'static str>,
    sources: Vec<(usize, usize, usize)>,
    report_changed: bool,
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

fn issue(kind: io::ErrorKind) -> &'static str {
    match kind {
        io::ErrorKind::InvalidData => "encoding",
        io::ErrorKind::PermissionDenied => "permission",
        io::ErrorKind::NotFound => "missing",
        _ => "read",
    }
}

struct Inputs {
    watcher: RecommendedWatcher,
    events: mpsc::Sender<Message>,
    rx: mpsc::Receiver<Message>,
}

fn inputs(root: &Path) -> io::Result<Inputs> {
    if !root.symlink_metadata()?.is_dir() {
        return Err(io::Error::other("invalid vault directory"));
    }
    let (tx, rx) = mpsc::channel();
    let fs_tx = tx.clone();
    let watched = root.to_path_buf();
    let mut watcher = RecommendedWatcher::new(
        move |event: notify::Result<notify::Event>| {
            if let Ok(e) = event
                && (matches!(e.kind, EventKind::Access(_))
                    || (!e.paths.is_empty()
                        && e.paths.iter().all(|path| {
                            path.strip_prefix(&watched).is_ok_and(|relative| {
                                relative.components().any(|part| {
                                    part.as_os_str().as_encoded_bytes().starts_with(b".")
                                })
                            })
                        })))
            {
                return;
            }
            let _ = fs_tx.send(Message::Change);
        },
        Config::default().with_follow_symlinks(false),
    )
    .map_err(io::Error::other)?;
    watcher
        .watch(root, RecursiveMode::Recursive)
        .map_err(io::Error::other)?;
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
        watcher,
        events,
        rx,
    })
}

impl Inputs {
    fn next(&self, deadline: Option<Instant>) -> Option<Message> {
        match deadline {
            Some(at) if Instant::now() >= at => None,
            Some(at) => self
                .rx
                .recv_timeout(at.saturating_duration_since(Instant::now()))
                .ok(),
            None => self.rx.recv().ok(),
        }
    }
}

/// The settings panel needs counts, not a simulation or a list of notes.
/// Reuse a single read-only index for successive queries until the panel closes.
pub fn inspect(root: PathBuf) -> io::Result<()> {
    let inputs = inputs(&root)?;
    let mut index = None;
    let mut deadline = None;
    let mut request = ColorRequest::default();
    let mut out = io::BufWriter::new(io::stdout().lock());
    loop {
        match inputs.next(deadline) {
            Some(Message::Exit) => return Ok(()),
            Some(Message::Change) => {
                deadline.get_or_insert_with(|| Instant::now() + Duration::from_millis(250));
                continue;
            }
            Some(Message::Frame(line)) => {
                request = serde_json::from_str(&line).map_err(io::Error::other)?;
            }
            Some(Message::Loaded(_)) => unreachable!(),
            None => {
                deadline = None;
                index = None;
            }
        }
        if index.is_none() {
            let (graph, metadata) = load_indexed_vault(&root)?;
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
    let (graph, metadata) = load_indexed_vault(&root).unwrap_or_else(|error| {
        changes.issue = Some(issue(error.kind()));
        Default::default()
    });
    changes.sources = sources(&metadata);
    let mut colors = Colors {
        metadata,
        ..Default::default()
    };
    let memory = Memory::default();
    let mut layout_id = session::key(&graph);
    let mut scene = {
        let initial = memory.join(&root, layout_id, graph.notes.len());
        changes.shared = initial.is_some();
        Scene::with_layout(graph, None, initial.as_ref())
    };
    let mut layout_dirty = true;
    let mut topology = true;
    let mut last_step = Instant::now();
    let mut stirring = false;
    let mut accumulator = 0f32;
    let mut loading = false;
    let mut dirty = false;
    let mut retry = false;
    let mut animation: Option<(Transition, Instant)> = None;
    const DURATION: Duration = Duration::from_millis(900);
    let mut deadline = None;
    let mut out = io::BufWriter::new(io::stdout().lock());
    loop {
        match inputs.next(deadline) {
            Some(Message::Exit) => return Ok(()),
            Some(Message::Frame(line)) if line == "rescan" => {
                // A removed folder can lose its watch even after a drive is
                // reconnected. Reattach it only to a real directory.
                if changes.issue == Some("missing")
                    && root.symlink_metadata().is_ok_and(|meta| meta.is_dir())
                {
                    let _ = inputs.watcher.unwatch(&root);
                    inputs
                        .watcher
                        .watch(&root, RecursiveMode::Recursive)
                        .map_err(io::Error::other)?;
                }
                retry = true;
                dirty = true;
                if !loading {
                    deadline = Some(Instant::now());
                }
            }
            Some(Message::Change) => {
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
                let root = root.clone();
                let previous = scene.clone();
                let sender = inputs.events.clone();
                let local = memory.clone();
                thread::spawn(move || {
                    let next = match load_indexed_vault(root) {
                        Ok((graph, metadata)) => {
                            let (unresolved, ambiguous) = (graph.unresolved, graph.ambiguous);
                            let layout = (graph.notes != previous.graph.notes
                                || graph.links != previous.graph.links)
                                .then(|| {
                                    let id = session::key(&graph);
                                    let saved = local.recall(id);
                                    Box::new(NewLayout {
                                        scene: Scene::with_layout(
                                            graph,
                                            Some(&previous),
                                            saved.as_deref(),
                                        ),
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
                        Err(error) => Err(error.kind()),
                    };
                    let _ = sender.send(Message::Loaded(next));
                });
            }
            Some(Message::Loaded(result)) => {
                loading = false;
                if dirty {
                    deadline = Some(Instant::now() + Duration::from_millis(250));
                }
                // A manual retry always gets a result, even if the same
                // problem persists. Ordinary identical saves remain quiet.
                let requested = !dirty && std::mem::take(&mut retry);
                let refresh = match result {
                    Ok(refresh) => refresh,
                    Err(kind) => {
                        let reason = issue(kind);
                        if requested || changes.issue != Some(reason) {
                            changes.issue = Some(reason);
                            changes.report_changed = true;
                            out.write_all(&0u32.to_le_bytes())?;
                            out.flush()?;
                        }
                        continue;
                    }
                };
                let next_sources = sources(&refresh.metadata);
                changes.report_changed |=
                    changes.issue.take().is_some() || requested || changes.sources != next_sources;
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
            && (changes.issue.is_some() || scene.graph.unresolved > 0 || scene.graph.ambiguous > 0))
    {
        packet["report"] = json!({
            "unresolved":scene.graph.unresolved, "ambiguous":scene.graph.ambiguous,
            "issue":changes.issue, "sources":changes.sources
        });
    }
    if let Some(paint) = paint {
        packet["paint"] = json!(paint);
    }
    if topology {
        let nodes: Vec<_> = scene
            .graph
            .notes
            .iter()
            .enumerate()
            .map(|(i, name)| {
                let file = name.rsplit('/').next().unwrap();
                json!([&file[..file.len() - 3], scene.radius(i), scene.degrees[i]])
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
