//! Persistent 3D coordinates and a perspective camera, independent of Qt.
use crate::Graph;
use glam::{Quat, Vec2, Vec3};

#[derive(Clone, Copy, Debug)]
pub struct Camera {
    pub yaw: f32,
    pub pitch: f32,
    pub zoom: f32,
}

impl Camera {
    pub(crate) fn project(
        self,
        world: &[Vec3],
        size: Vec2,
        positions: &mut [Vec2],
        depth: &mut [f32],
    ) {
        let rotation = Quat::from_rotation_x(self.pitch) * Quat::from_rotation_y(self.yaw);
        const FIT_DISTANCE: f32 = 3.15;
        let distance = FIT_DISTANCE / self.zoom.clamp(0.45, 4.);
        let mut focal = size.y.min(size.x * 1.4) * 1.1;
        // Fit the perspective projection at 100%, even on a narrow display.
        // Measure at the neutral distance so zooming in still leaves the frame.
        let mut extent = Vec2::ZERO;
        for ((&p, out), z) in world.iter().zip(positions.iter_mut()).zip(depth) {
            let view = rotation * p;
            extent = extent.max(view.truncate().abs() / (FIT_DISTANCE - view.z).max(0.15));
            let range = distance - view.z;
            // A zero scale tells the host to cull points behind the near plane.
            *z = if range > 0.15 {
                (FIT_DISTANCE / range).min(4.)
            } else {
                0.
            };
            *out = view.truncate() / range.max(0.15);
        }
        let fit = size * 0.455 / extent.max(Vec2::splat(0.001));
        focal = focal.min(fit.min_element());
        for point in positions {
            *point = size * 0.5 + *point * focal;
        }
    }
}

// Seed a third axis by stable note path. Springs along links bring neighbors
// closer in depth, anchored by their initial depth so the volume stays open.
pub(crate) fn constellation(graph: &Graph, anchors: &[Vec2], degrees: &[usize]) -> Vec<Vec3> {
    if anchors.len() < 2 {
        return vec![Vec3::ZERO; anchors.len()];
    }
    let initial: Vec<_> = graph
        .notes
        .iter()
        .map(|s| {
            let h = s
                .bytes()
                .fold(2166136261_u32, |v, b| (v ^ b as u32).wrapping_mul(16777619));
            (h as f32 / u32::MAX as f32 - 0.5) * 2.
        })
        .collect();
    let mut depth = initial.clone();
    let mut sum = vec![0.; depth.len()];
    for _ in 0..12 {
        sum.fill(0.);
        for &(a, b) in &graph.links {
            sum[a] += depth[b];
            sum[b] += depth[a];
        }
        for (i, z) in depth.iter_mut().enumerate() {
            *z = (initial[i] + sum[i] * 0.7) / (1. + degrees[i] as f32 * 0.7);
        }
    }
    let bounds = anchors.iter().fold(Vec2::splat(0.5), |m, p| m.max(p.abs()));
    anchors
        .iter()
        .zip(depth)
        .map(|(&p, z)| {
            let xy = p / bounds * 2.2;
            Vec3::new(xy.x.asinh() * 1.1, xy.y.asinh() * 0.74, z * 1.4)
        })
        .collect()
}
