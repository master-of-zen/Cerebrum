//! Force-directed layout in world units. One unit is the minimum note spacing.
//! A flat Barnes–Hut tree approximates distant groups, with direct forces and
//! collision constraints for close neighbors. All scratch space is reused.
use glam::Vec2;
use serde::{Deserialize, Serialize};

/// Beyond this many links, spread the neighbors of a hub across a larger
/// area and limit its total spring pull to leave room for those neighbors.
pub(crate) const HUB_FANOUT: usize = 64;

/// Percentages relative to the default graph. These are display settings.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct Forces {
    pub center: u16,
    pub repel: u16,
    pub link: u16,
    pub distance: u16,
}

impl Default for Forces {
    fn default() -> Self {
        Self {
            center: 100,
            repel: 100,
            link: 100,
            distance: 100,
        }
    }
}

impl Forces {
    pub fn valid(self) -> bool {
        [self.center, self.repel, self.link, self.distance]
            .into_iter()
            .all(|v| (10..=300).contains(&v))
    }
}

#[derive(Clone, Copy, Default)]
struct Cell {
    center: Vec2,
    mass: f32,
    cutoff2: f32,
    // Traversal is in preorder. Jump past the entire subtree when far away.
    next: usize,
    start: usize,
    end: usize,
}

#[derive(Default, Clone)]
struct Tree {
    cells: Vec<Cell>,
    order: Vec<usize>,
}

fn partition(indices: &mut [usize], before: impl Fn(usize) -> bool) -> usize {
    let mut i = 0;
    let mut j = indices.len();
    while i < j {
        if before(indices[i]) {
            i += 1;
        } else {
            j -= 1;
            indices.swap(i, j);
        }
    }
    i
}

impl Tree {
    fn build(&mut self, points: &[Vec2]) {
        let (mut lo, mut hi) = (points[0], points[0]);
        for &p in points {
            lo = lo.min(p);
            hi = hi.max(p);
        }
        self.cells.clear();
        self.order.clear();
        self.order.extend(0..points.len());
        self.branch(
            points,
            0,
            points.len(),
            (lo + hi) * 0.5,
            (hi - lo).max_element() * 0.5,
        );
    }

    fn branch(&mut self, points: &[Vec2], start: usize, end: usize, mid: Vec2, half: f32) -> Vec2 {
        let id = self.cells.len();
        self.cells.push(Cell::default());
        let mass = (end - start) as f32;
        let leaf = end - start <= 5 || half < 0.0001;
        let mut sum = Vec2::ZERO;
        if leaf {
            for &i in &self.order[start..end] {
                sum += points[i];
            }
        } else {
            let cut = start + partition(&mut self.order[start..end], |i| points[i].x < mid.x);
            let r = half * 0.5;
            for (a, b, x) in [(start, cut, -r), (cut, end, r)] {
                let split = a + partition(&mut self.order[a..b], |i| points[i].y < mid.y);
                if split > a {
                    sum += self.branch(points, a, split, mid + Vec2::new(x, -r), r);
                }
                if b > split {
                    sum += self.branch(points, split, b, mid + Vec2::new(x, r), r);
                }
            }
        }
        let center = sum / mass;
        // Keep every possible contact out of the far-field approximation.
        let reach = ((center - mid).abs() + Vec2::splat(half)).length() + 1.;
        self.cells[id] = Cell {
            center,
            mass,
            cutoff2: reach.max(half * 2.15).powi(2),
            next: self.cells.len(),
            start,
            end: if leaf { end } else { start },
        };
        sum
    }

    fn push(&self, points: &[Vec2], i: usize, charge: f32) -> Vec2 {
        let p = points[i];
        let mut force = Vec2::ZERO;
        let mut id = 0;
        while id < self.cells.len() {
            let cell = &self.cells[id];
            let delta = p - cell.center;
            let d2 = delta.length_squared();
            if d2 > cell.cutoff2 {
                force += delta * (charge * cell.mass / d2);
                id = cell.next;
                continue;
            }
            for &j in &self.order[cell.start..cell.end] {
                if i == j {
                    continue;
                }
                let delta = p - points[j];
                let d2 = delta.length_squared();
                force += delta * (charge / d2.max(0.16));
                if d2 < 1. {
                    let unit = if d2 > 1e-10 {
                        delta / d2.sqrt()
                    } else if i < j {
                        Vec2::X
                    } else {
                        -Vec2::X
                    };
                    force += (unit - delta) * 0.46;
                }
            }
            id += 1;
        }
        force
    }
}

#[derive(Clone)]
struct Spring {
    a: usize,
    b: usize,
    weight: f32,
    bias: f32,
}

#[derive(Clone)]
pub(crate) struct Solver {
    tree: Tree,
    velocities: Vec<Vec2>,
    forces: Vec<Vec2>,
    springs: Vec<Spring>,
}

/// A short segment of the Galaxy flow, in graph units. Predicting one pose
/// per quarter second lets the renderer sample it at any frame rate without
/// rebuilding the Barnes–Hut tree on every frame.
#[derive(Clone, Default)]
pub(crate) struct Galaxy {
    target: Vec<Vec2>,
    remaining: f32,
}

impl Galaxy {
    const STEP: f32 = 0.25;
    const EDGE_RADIANS_PER_SECOND: f32 = 0.03;

    pub fn reset(&mut self) {
        self.remaining = 0.;
    }

    pub fn advance(
        &mut self,
        points: &mut [Vec2],
        solver: &mut Solver,
        settings: Forces,
        mut seconds: f32,
    ) {
        while seconds > 0. {
            if self.remaining == 0. {
                self.target.clear();
                self.target.extend_from_slice(points);
                let radius2 = points.iter().map(|p| p.length_squared()).fold(0., f32::max);
                let turn = Self::EDGE_RADIANS_PER_SECOND * Self::STEP / radius2.max(1e-6);
                for p in &mut self.target {
                    // Angular speed rises quadratically with radius. Rotate
                    // exactly so the tangential push never pumps points outward.
                    *p = Vec2::from_angle(turn * p.length_squared()).rotate(*p);
                }
                // Springs, repulsion and contact still constrain the moving
                // graph. Without them, differential rotation winds up links.
                solver.tick(&mut self.target, settings, 0.12, &[], None);
                self.remaining = Self::STEP;
            }
            let dt = seconds.min(self.remaining);
            let fraction = dt / self.remaining;
            for (p, &target) in points.iter_mut().zip(&self.target) {
                *p = p.lerp(target, fraction);
            }
            self.remaining -= dt;
            seconds -= dt;
        }
    }
}

impl Solver {
    pub fn new(links: &[(usize, usize)], degrees: &[usize]) -> Self {
        let springs = links
            .iter()
            .map(|&(a, b)| {
                let da = degrees[a] as f32;
                let db = degrees[b] as f32;
                let strength = (HUB_FANOUT as f32 / da.max(db)).min(1.);
                Spring {
                    a,
                    b,
                    weight: 0.44 / da.min(db).sqrt() * strength,
                    bias: da / (da + db),
                }
            })
            .collect();
        Self {
            tree: Tree::default(),
            velocities: vec![Vec2::ZERO; degrees.len()],
            forces: vec![Vec2::ZERO; degrees.len()],
            springs,
        }
    }

    pub fn tick(
        &mut self,
        points: &mut [Vec2],
        settings: Forces,
        alpha: f32,
        retained: &[Option<Vec2>],
        pin: Option<usize>,
    ) {
        if points.len() < 2 {
            return;
        }
        self.tree.build(points);
        let center = 0.022 * settings.center as f32 * 0.01 * alpha;
        let charge = 0.016 * settings.repel as f32 * 0.01 * alpha;
        let distance = 2.0 * settings.distance as f32 * 0.01;
        let attraction = settings.link as f32 * 0.01 * alpha;
        for (i, &p) in points.iter().enumerate() {
            let mut force = self.tree.push(points, i, charge) - p * center;
            if let Some(Some(base)) = retained.get(i) {
                force += (*base - p) * (0.16 * alpha);
            }
            self.forces[i] = force;
        }
        for &Spring { a, b, weight, bias } in &self.springs {
            let delta = points[b] - points[a];
            let tension = (1. - distance / delta.length().max(0.01)) * weight * attraction;
            let force = delta * tension;
            self.forces[a] += force * (1. - bias);
            self.forces[b] -= force * bias;
        }
        for (i, p) in points.iter_mut().enumerate() {
            let v = &mut self.velocities[i];
            if Some(i) == pin {
                *v = Vec2::ZERO;
            } else {
                *v = ((*v + self.forces[i]) * 0.68).clamp_length_max(alpha * 1.7 + 0.08);
                *p += *v;
            }
        }
    }
}
