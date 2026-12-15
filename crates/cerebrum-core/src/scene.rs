//! Layout and interaction in logical pixels. No graphics API dependencies.
use crate::forces::{Forces, Galaxy, HUB_FANOUT, Solver};
use crate::{
    Graph,
    space::{Camera, constellation},
};
use glam::Vec2;

/// Flat graph camera. Pan is in logical pixels, relative to the viewport center.
#[derive(Clone, Copy)]
pub struct FlatView {
    pub pan: Vec2,
    pub zoom: f32,
    pub minimal: bool,
}

impl Default for FlatView {
    fn default() -> Self {
        Self {
            pan: Vec2::ZERO,
            zoom: 1.,
            minimal: false,
        }
    }
}

/// An in-memory pose in graph units. The host matches the graph before
/// restoring it. Camera, interaction, titles and links are deliberately absent.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Layout {
    pub anchors: Vec<[f32; 2]>,
    pub forces: Forces,
}

impl Layout {
    pub fn valid_for(&self, count: usize) -> bool {
        self.anchors.len() == count
            && self.forces.valid()
            && self.anchors.iter().flatten().all(|v| v.abs() <= 1_000_000.)
    }
}

#[derive(Clone)]
pub struct Scene {
    pub graph: Graph,
    pub degrees: Vec<usize>,
    phases: Vec<f32>,
    anchors: Vec<Vec2>,
    world: Option<Vec<glam::Vec3>>,
    pub depth: Vec<f32>,
    pub positions: Vec<Vec2>,
    pub focus: Option<usize>,
    /// Visual scale for picking. Layout and the base radii stay unchanged.
    pub node_scale: f32,
    dragged: Option<usize>,
    drag_moved: bool,
    pub flat: FlatView,
    solver: Solver,
    galaxy: Galaxy,
    settings: Forces,
    remaining: u16,
    extent: f32,
    fixed_extent: Option<f32>,
    dynamic: bool,
}

impl Scene {
    pub fn new(graph: Graph, previous: Option<&Scene>) -> Self {
        Self::with_layout(graph, previous, None)
    }

    pub fn layout(&self) -> Layout {
        let mut layout = Layout::default();
        self.copy_layout(&mut layout);
        layout
    }

    /// Reuse the current session snapshot's storage when the graph is moving.
    pub fn copy_layout(&self, layout: &mut Layout) {
        layout.forces = self.settings;
        layout.anchors.clear();
        layout
            .anchors
            .extend(self.anchors.iter().map(Vec2::to_array));
    }

    /// A 3D or paused view has a stationary layout even if it has ticks
    /// left for the next time 2D physics runs. Never share a live grab.
    pub fn at_rest(&self) -> bool {
        self.dragged.is_none() && !self.settling()
    }

    pub fn with_layout(graph: Graph, previous: Option<&Scene>, saved: Option<&Layout>) -> Self {
        let n = graph.notes.len();

        let mut neighbors = vec![Vec::new(); n];
        for &(a, b) in &graph.links {
            neighbors[a].push(b);
            neighbors[b].push(a);
        }
        let degrees: Vec<_> = neighbors.iter().map(Vec::len).collect();
        let saved = saved.filter(|p| p.valid_for(n));
        let mut solver = Solver::new(&graph.links, &degrees);
        let settings = saved.map_or_else(
            || previous.map_or_else(Forces::default, |p| p.settings),
            |p| p.forces,
        );
        let mut anchors = if let Some(layout) = saved {
            layout.anchors.iter().copied().map(Vec2::from).collect()
        } else {
            let retained: Vec<_> = graph
                .notes
                .iter()
                .map(|name| {
                    previous.and_then(|old| {
                        old.graph
                            .notes
                            .binary_search(name)
                            .ok()
                            .map(|j| old.anchors[j])
                    })
                })
                .collect();
            let mut anchors = seed(&graph, &neighbors, &retained);
            let steps = if previous.is_some() {
                38
            } else if n < 2000 {
                112
            } else {
                48
            };
            for step in 0..steps {
                let alpha = (1. - step as f32 / steps as f32).powf(1.4);
                solver.tick(&mut anchors, settings, alpha, &retained, None);
            }
            anchors
        };
        if n == 1 {
            anchors[0] = Vec2::ZERO;
        }
        Self {
            extent: bounds(&anchors),
            fixed_extent: previous.and_then(|p| p.fixed_extent),
            settings,
            solver,
            galaxy: Galaxy::default(),
            dynamic: false,
            flat: previous.map_or_else(FlatView::default, |p| p.flat),
            remaining: if saved.is_none() && previous.is_none() && n > 1 {
                80
            } else {
                0
            },
            phases: graph.notes.iter().map(|name| phase(name)).collect(),
            world: None,
            depth: vec![1.; n],
            graph,
            degrees,
            anchors,
            positions: vec![Vec2::ZERO; n],
            focus: None,
            node_scale: previous.map_or(1., |old| old.node_scale),
            dragged: None,
            drag_moved: false,
        }
    }

    /// Update a bounded number of fixed simulation ticks. The host can stop
    /// sending frames when this returns false. Pointer events alone do not
    /// advance time. This also keeps motion independent of the input rate.
    pub fn advance(&mut self, settings: Forces, ticks: u16, live: bool) -> bool {
        self.dynamic = live;
        if !live || self.anchors.len() < 2 {
            return false;
        }
        if self.settings != settings {
            self.settings = settings;
            self.remaining = 140;
        }
        if self.remaining == 0 {
            return false;
        }
        self.galaxy.reset();
        if ticks > 0 {
            self.world = None;
        }
        for _ in 0..ticks.min(self.remaining) {
            let alpha = (self.remaining as f32 / 145.).powf(1.4);
            self.solver
                .tick(&mut self.anchors, self.settings, alpha, &[], self.dragged);
            self.remaining -= 1;
            if self.dragged.is_none() {
                // Ease the fit per simulation step, independent of frame rate.
                let target = bounds(&self.anchors);
                let amount = if self.remaining == 0 { 1. } else { 0.1 };
                self.extent += (target - self.extent) * amount;
            }
        }
        self.remaining > 0
    }

    pub fn settling(&self) -> bool {
        self.dynamic && self.remaining > 0 && self.anchors.len() > 1
    }

    /// Apply continuous, low-energy rotation after the initial solve. The
    /// caller supplies elapsed animation time, already scaled by speed.
    pub fn stir(&mut self, seconds: f32) -> bool {
        if !self.dynamic
            || !self.at_rest()
            || self.anchors.len() < 2
            || seconds <= 0.
            || !seconds.is_finite()
        {
            return false;
        }
        self.galaxy.advance(
            &mut self.anchors,
            &mut self.solver,
            self.settings,
            seconds.min(3.),
        );
        self.extent = bounds(&self.anchors);
        self.world = None;
        true
    }

    /// While tuning forces, keep a world unit the same size on screen. An
    /// automatic fit would zoom out as repulsion increases, masking its effect.
    pub fn hold_scale(&mut self, hold: bool) {
        if hold {
            self.fixed_extent.get_or_insert(self.extent);
        } else {
            self.fixed_extent = None;
        }
    }

    fn scale(&self, size: Vec2) -> f32 {
        size.min_element() * 0.48 / self.fixed_extent.unwrap_or(self.extent) * self.flat.zoom
    }

    pub fn radius(&self, i: usize) -> f32 {
        if self.flat.minimal {
            // Small notes share a uniform dot. Only well-connected notes grow.
            let density = (512. / self.anchors.len().max(1) as f32)
                .sqrt()
                .clamp(0.42, 3.5);
            let size = (self.degrees[i] as f32 / 6.4).sqrt().clamp(1., 2.35);
            return density * size * 2.62;
        }
        let density = (120.0 / self.anchors.len().max(1) as f32)
            .powf(0.23)
            .clamp(0.28, 1.3);
        density * (2.7 + 1.55 * (self.degrees[i] as f32).sqrt().min(6.0))
    }

    /// Pass None to disable interaction. Coordinates and sizes use the same units.
    pub fn frame(
        &mut self,
        size: [f32; 2],
        seconds: f32,
        pointer: Option<[f32; 2]>,
        down: bool,
        camera: Option<Camera>,
    ) {
        self.project(size, seconds, camera);
        self.interact(size, pointer, down);
    }

    fn project(&mut self, size: [f32; 2], seconds: f32, camera: Option<Camera>) {
        let size = Vec2::from(size).max(Vec2::splat(1.));
        if let Some(camera) = camera {
            let world = self
                .world
                .get_or_insert_with(|| constellation(&self.graph, &self.anchors, &self.degrees));
            camera.project(world, size, &mut self.positions, &mut self.depth);
        } else {
            self.depth.fill(1.);
            let center = size * 0.5 + self.flat.pan;
            let scale = self.scale(size);
            let amplitude = if self.anchors.len() < 2 || seconds == 0. {
                0.
            } else {
                (0.09 / (self.anchors.len() as f32).sqrt()).min(0.015) * size.min_element()
            };
            for (i, (&p, out)) in self.anchors.iter().zip(&mut self.positions).enumerate() {
                *out = center + p * scale;
                if amplitude > 0. {
                    *out += Vec2::from_angle(seconds * 0.24 + self.phases[i]) * amplitude;
                }
            }
        }
    }

    pub fn interact(&mut self, size: [f32; 2], pointer: Option<[f32; 2]>, down: bool) {
        let size = Vec2::from(size).max(Vec2::splat(1.));
        let mouse = pointer.map(Vec2::from);
        let nearest = mouse.and_then(|m| {
            self.positions
                .iter()
                .enumerate()
                .map(|(i, p)| (i, p.distance_squared(m)))
                .filter(|&(i, d)| {
                    self.depth[i] > 0.
                        && d < (self.radius(i) * self.node_scale * self.depth[i] + 6.).powi(2)
                })
                .min_by(|a, b| a.1.total_cmp(&b.1))
                .map(|p| p.0)
        });
        if !down || mouse.is_none() {
            // A long hold can cool the simulation while the note is pinned.
            // On release it should respond to its neighbors again.
            if self.drag_moved {
                self.remaining = self.remaining.max(100);
                self.drag_moved = false;
            }
            self.dragged = None;
        } else if self.dragged.is_none() {
            self.dragged = nearest;
        }
        self.focus = self.dragged.or(nearest);
        if let (Some(i), Some(m)) = (self.dragged, mouse) {
            let shift = m.clamp(Vec2::ZERO, size) - self.positions[i];
            self.positions[i] += shift;
            if self.dynamic && self.anchors.len() > 1 {
                let movement = shift / self.scale(size);
                self.anchors[i] += movement;
                if movement.length_squared() > 0.000001 {
                    self.world = None;
                    self.galaxy.reset();
                    self.drag_moved = true;
                    self.remaining = 120;
                }
                return;
            }
            for &(a, b) in &self.graph.links {
                if a == i || b == i {
                    let other = if a == i { b } else { a };
                    self.positions[other] += shift * 0.12;
                }
            }
        }
    }
}

// Fit the same disk in every 2D mode. An axis-aligned box changes size as
// the outermost notes turn, making the camera zoom in and out on its own.
fn bounds(anchors: &[Vec2]) -> f32 {
    anchors
        .iter()
        .map(|p| p.length_squared())
        .fold(1.5 * 1.5, f32::max)
        .sqrt()
}

// A note's phase must be independent of its sorted index. Inserting a file
// near the start of the alphabet should not move every other note.
fn phase(name: &str) -> f32 {
    let h = name.bytes().fold(2166136261_u32, |v, b| {
        (v ^ u32::from(b)).wrapping_mul(16777619)
    });
    h as f32 * (std::f32::consts::TAU / u32::MAX as f32)
}

fn seed(graph: &Graph, neighbors: &[Vec<usize>], retained: &[Option<Vec2>]) -> Vec<Vec2> {
    const GOLDEN_ANGLE: f32 = 2.3999631;
    let n = neighbors.len();
    let mut points = Vec::with_capacity(n);
    let mut rank = neighbors.iter().filter(|v| !v.is_empty()).count();
    for (i, edges) in neighbors.iter().enumerate() {
        let base = Vec2::from_angle(phase(&graph.notes[i]));
        let mut sum = Vec2::ZERO;
        let mut count = 0;
        for &j in edges {
            if let Some(p) = retained[j] {
                sum += p;
                count += 1;
            }
        }
        let mut p = base;
        if edges.is_empty() {
            p = Vec2::from_angle(rank as f32 * GOLDEN_ANGLE + base.x * 0.12)
                * (rank as f32 + 0.5).sqrt();
            p *= 0.85;
            rank += 1;
        } else if count > 0 {
            p = sum / count as f32 + base;
        }
        points.push(retained[i].unwrap_or(p));
    }
    if retained.iter().any(Option::is_some) {
        return points;
    }
    // Diffuse each seed through its local neighborhood. This places dense
    // clusters together before the spring pass separates individual notes.
    let mut next = points.clone();
    for _ in 0..12 {
        for (i, edges) in neighbors.iter().enumerate() {
            if !edges.is_empty() {
                let avg = edges.iter().map(|&j| points[j]).sum::<Vec2>() / edges.len() as f32;
                next[i] = points[i].lerp(avg, 0.6);
            }
        }
        std::mem::swap(&mut points, &mut next);
    }
    for (i, p) in points.iter_mut().enumerate() {
        if !neighbors[i].is_empty() {
            let angle = phase(&graph.notes[i]);
            let fanout = neighbors[i]
                .iter()
                .map(|&j| neighbors[j].len())
                .max()
                .unwrap();
            let crowded = fanout.max(neighbors[i].len()).saturating_sub(HUB_FANOUT);
            let space = n.saturating_sub(crowded) as f32;
            *p = (*p * 2.5).clamp_length_max(0.86) * space.sqrt() + Vec2::from_angle(angle) * 0.35;
            if fanout > HUB_FANOUT {
                // Otherwise thousands of points can start in one collision
                // cell, forcing all-pairs contact checks on the first tick.
                let area = (fanout - HUB_FANOUT) as f32 * angle / std::f32::consts::TAU;
                *p += Vec2::from_angle(i as f32 * GOLDEN_ANGLE) * (0.7 * area.sqrt());
            }
        }
    }
    points
}

/// A mapping between consecutive layouts, indexed by stable vault-relative paths.
/// Departing points follow the old camera until their opacity reaches zero.
pub struct Transition {
    pub old: Scene,
    pub previous: Vec<Option<usize>>,
    pub removed: Vec<usize>,
    pub added_links: Vec<usize>,
    pub removed_links: Vec<(usize, usize)>,
    origins: Vec<Option<usize>>,
}

impl Transition {
    pub fn new(old: Scene, next: &mut Scene) -> Self {
        let previous: Vec<_> = next
            .graph
            .notes
            .iter()
            .map(|name| old.graph.notes.binary_search(name).ok())
            .collect();
        let mut removed = Vec::new();
        let mut indices = vec![None; old.graph.notes.len()];
        for (i, &j) in previous.iter().enumerate() {
            if let Some(j) = j {
                indices[j] = Some(i);
                if old.dragged == Some(j) {
                    next.dragged = Some(i);
                    next.drag_moved = old.drag_moved;
                }
            }
        }
        let mut origins = previous.clone();
        let mut added_links = Vec::new();
        for (index, &(a, b)) in next.graph.links.iter().enumerate() {
            if let (Some(i), Some(j)) = (previous[a], previous[b]) {
                if old.graph.links.binary_search(&(i, j)).is_ok() {
                    continue;
                }
            } else {
                // A new note grows out of a retained neighbor.
                if origins[a].is_none() {
                    origins[a] = previous[b];
                }
                if origins[b].is_none() {
                    origins[b] = previous[a];
                }
            }
            added_links.push(index);
        }
        let remap: Vec<_> = indices
            .iter()
            .enumerate()
            .map(|(j, i)| {
                i.unwrap_or_else(|| {
                    removed.push(j);
                    previous.len() + removed.len() - 1
                })
            })
            .collect();
        let removed_links = old
            .graph
            .links
            .iter()
            .map(|&(a, b)| (remap[a], remap[b]))
            .filter(|pair| next.graph.links.binary_search(pair).is_err())
            .collect();
        Self {
            old,
            previous,
            removed,
            added_links,
            removed_links,
            origins,
        }
    }

    /// Both endpoints use the current camera, including during a resize or orbit.
    /// Interpolate before hit testing, so the pointer follows the visible nodes.
    pub fn project(
        &mut self,
        next: &mut Scene,
        size: [f32; 2],
        seconds: f32,
        camera: Option<Camera>,
        fraction: f32,
    ) -> f32 {
        self.old.flat = next.flat;
        self.old.fixed_extent = next.fixed_extent;
        self.old.project(size, seconds, camera);
        next.project(size, seconds, camera);
        let t = fraction.clamp(0., 1.);
        let smooth = t * t * (3. - 2. * t);
        for (i, &origin) in self.origins.iter().enumerate() {
            if let Some(j) = origin
                && self.old.depth[j] > 0.
                && next.depth[i] > 0.
            {
                next.positions[i] = self.old.positions[j].lerp(next.positions[i], smooth);
                next.depth[i] = self.old.depth[j] + (next.depth[i] - self.old.depth[j]) * smooth;
            }
        }
        smooth
    }
}
