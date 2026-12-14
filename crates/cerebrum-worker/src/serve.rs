use crate::session::{self, Key, Memory};
use cerebrum_core::{
    forces::Forces,
    load_vault,
    scene::{Scene, Transition},
};
use notify::{Config, EventKind, RecommendedWatcher, RecursiveMode, Watcher};
use serde_json::json;
use std::{
    io::{self, BufRead, Write},
    path::PathBuf,
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};

enum Message {
    Frame(String),
    Change,
    Loaded(Option<Box<Refresh>>),
    Exit,
}

struct Refresh {
    scene: Scene,
    id: Key,
    recalled: bool,
}

#[derive(Default)]
struct Changes {
    shared: bool,
    recalled: bool,
    revision: u32,
    added: Vec<usize>,
}

pub fn run(root: PathBuf) -> io::Result<()> {
    if !root.symlink_metadata()?.is_dir() {
        return Err(io::Error::other("invalid vault directory"));
    }
    let (tx, rx) = mpsc::channel();
    let fs_tx = tx.clone();
    let watched = root.clone();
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
        .watch(&root, RecursiveMode::Recursive)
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
    let graph = load_vault(&root)?;
    let memory = Memory::default();
    let mut layout_id = session::key(&graph);
    let mut changes = Changes::default();
    let mut scene = {
        let initial = memory.join(&root, layout_id, graph.notes.len());
        changes.shared = initial.is_some();
        Scene::with_layout(graph, None, initial.as_ref())
    };
    let mut layout_dirty = true;
    let mut topology = true;
    let mut last_step = Instant::now();
    let mut accumulator = 0f32;
    let mut loading = false;
    let mut dirty = false;
    let mut animation: Option<(Transition, Instant)> = None;
    const DURATION: Duration = Duration::from_millis(900);
    let mut deadline = None;
    let mut out = io::BufWriter::new(io::stdout().lock());
    loop {
        let message = if let Some(at) = deadline {
            let now = Instant::now();
            if now >= at {
                None
            } else {
                rx.recv_timeout(at - now).ok()
            }
        } else {
            rx.recv().ok()
        };
        match message {
            Some(Message::Exit) => return Ok(()),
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
                let sender = events.clone();
                let local = memory.clone();
                thread::spawn(move || {
                    let next = match load_vault(root) {
                        Ok(graph)
                            if graph.notes != previous.graph.notes
                                || graph.links != previous.graph.links =>
                        {
                            let id = session::key(&graph);
                            let saved = local.recall(id);
                            Some(Box::new(Refresh {
                                scene: Scene::with_layout(graph, Some(&previous), saved.as_deref()),
                                id,
                                recalled: saved.is_some(),
                            }))
                        }
                        Err(_) => {
                            eprintln!("Refresh failed. Keeping previous graph.");
                            None
                        }
                        _ => None,
                    };
                    let _ = sender.send(Message::Loaded(next));
                });
            }
            Some(Message::Loaded(result)) => {
                loading = false;
                if dirty {
                    deadline = Some(Instant::now() + Duration::from_millis(250));
                }
                if let Some(next) = result {
                    layout_id = next.id;
                    layout_dirty = true;
                    let old = std::mem::replace(&mut scene, next.scene);
                    let transition = Transition::new(old, &mut scene);
                    changes.recalled = next.recalled;
                    changes.revision = changes.revision.wrapping_add(1);
                    changes.added.clone_from(&transition.added_links);
                    animation = Some((transition, Instant::now()));
                    topology = true;
                    // Wake the host even if the camera has settled to idle.
                    out.write_all(&0u32.to_le_bytes())?;
                    out.flush()?;
                }
            }
            Some(Message::Frame(line)) => {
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
                // Older clients omit the flag and always follow the fitted view.
                let (extra, hold_scale) = match extra {
                    [options @ .., hold] if options.len() == 7 => (options, *hold > 0.),
                    _ => (extra, false),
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
                // Integrate in fixed ticks, with bounded catch-up after suspend.
                let live = camera.is_none() && speed > 0.;
                if live {
                    accumulator += (now - last_step).as_secs_f32().min(0.1) * 48. * speed;
                }
                last_step = now;
                let ticks = accumulator as u16;
                accumulator -= ticks as f32;
                scene.advance(forces, ticks, live);
                let pointer = (x >= 0. && y >= 0.).then_some([x, y]);
                if animation
                    .as_ref()
                    .is_some_and(|(_, start)| start.elapsed() >= DURATION)
                {
                    animation = None;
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
                    memory.remember(layout_id, scene.layout());
                    layout_dirty = false;
                }
                send(
                    &mut out,
                    &scene,
                    topology,
                    camera.is_some(),
                    tween,
                    &changes,
                )?;
                topology = false;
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
) -> io::Result<()> {
    let mut meta = Vec::new();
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
        let mut packet = json!({"nodes":nodes,"links":scene.graph.links});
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
        }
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
