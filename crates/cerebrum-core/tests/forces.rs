use cerebrum_core::{
    Graph,
    forces::Forces,
    scene::{Layout, Scene},
};
use glam::Vec2;

fn graph() -> Graph {
    // Two hubs, two disconnected notes, and a bridge.
    Graph {
        notes: (0..48).map(|i| format!("Note {i:02}.md")).collect(),
        links: (1..23)
            .map(|i| (0, i))
            .chain([(0, 23)])
            .chain((24..46).map(|i| (23, i)))
            .collect(),
        ..Graph::default()
    }
}

fn settle(scene: &mut Scene, settings: Forces) {
    for _ in 0..100 {
        if !scene.advance(settings, 2, true) {
            assert!(!scene.settling());
            return;
        }
    }
    panic!("The graph did not go idle");
}

#[test]
fn fit_preserves_distances_in_wide_and_tall_viewports() {
    let mut scene = Scene::new(graph(), None);
    settle(&mut scene, Forces::default());
    scene.frame([1800., 900.], 0., None, false, None);
    let wide = scene.positions.clone();
    scene.frame([900., 1800.], 0., None, false, None);
    for (i, p) in scene.positions.iter().enumerate() {
        assert!(p.distance(wide[i] + Vec2::new(-450., 450.)) < 0.001);
        assert!(p.x >= 0. && p.x <= 900. && p.y >= 0. && p.y <= 1800.);
    }
    scene.flat.zoom = 2.25;
    scene.flat.pan = Vec2::new(150., -35.);
    scene.frame([1800., 900.], 0., None, false, None);
    let center = Vec2::new(900., 450.);
    for (&before, &after) in wide.iter().zip(&scene.positions) {
        let expected = center + (before - center) * scene.flat.zoom + scene.flat.pan;
        assert!(expected.distance(after) < 0.001);
    }
}

#[test]
fn drag_moves_neighbors_then_cools_without_more_idle_updates() {
    let mut scene = Scene::new(graph(), None);
    let settings = Forces::default();
    let size = [1200., 720.];
    settle(&mut scene, settings);
    scene.frame(size, 0., None, false, None);
    let original = scene.positions.clone();
    let target = [700., 200.];
    scene.frame(size, 0., Some(original[0].to_array()), true, None);
    scene.frame(size, 0., Some(target), true, None);
    assert!(scene.settling());
    for _ in 0..4 {
        scene.advance(settings, 2, true);
        scene.frame(size, 0., Some(target), true, None);
        assert!(scene.positions[0].distance(target.into()) < 0.01);
    }
    assert!(scene.positions[1].distance(original[1]) > 1.);
    // Hold the note in place longer than the cooling period.
    settle(&mut scene, settings);
    scene.frame(size, 0., Some(target), true, None);
    assert!(scene.positions[0].distance(target.into()) < 0.01);
    assert!(!scene.settling());
    scene.frame(size, 0., None, false, None);
    assert!(scene.settling());
    settle(&mut scene, settings);
    scene.frame(size, 0., None, false, None);
    assert!(scene.positions[0].distance(target.into()) > 1.);
    let resting = scene.positions.clone();
    assert!(!scene.advance(settings, 20, true));
    scene.frame(size, 0., None, false, None);
    assert_eq!(scene.positions, resting);
    assert_eq!(scene.graph, graph());
}

#[test]
fn force_controls_change_geometry_and_pause_freezes_it() {
    let mut scene = Scene::new(graph(), None);
    let size = [1000., 1000.];
    settle(&mut scene, Forces::default());
    scene.frame(size, 0., None, false, None);
    let before = scene.positions.clone();
    for settings in [
        Forces {
            center: 180,
            ..Forces::default()
        },
        Forces {
            repel: 220,
            ..Forces::default()
        },
        Forces {
            link: 40,
            ..Forces::default()
        },
        Forces {
            distance: 200,
            ..Forces::default()
        },
    ] {
        let mut edited = scene.clone();
        assert!(!edited.advance(settings, 90, false));
        edited.frame(size, 0., None, false, None);
        assert_eq!(before, edited.positions);
        assert!(edited.advance(settings, 0, true));
        settle(&mut edited, settings);
        edited.frame(size, 0., None, false, None);
        assert!(edited.positions.iter().all(|p| p.is_finite()));
        assert!(
            edited
                .positions
                .iter()
                .zip(&before)
                .any(|(p, q)| p.distance(*q) > 10.)
        );
    }
}

#[test]
fn tuning_keeps_the_camera_still_until_refit() {
    let size = [900., 900.];
    let mut start = Scene::new(graph(), None);
    settle(&mut start, Forces::default());
    start.hold_scale(true);
    start.frame(size, 0., None, false, None);
    let spread = |scene: &Scene| {
        scene
            .positions
            .iter()
            .map(|p| p.distance(Vec2::splat(450.)))
            .sum::<f32>()
    };
    let mut pulled = start.clone();
    settle(
        &mut pulled,
        Forces {
            center: 280,
            ..Forces::default()
        },
    );
    pulled.frame(size, 0., None, false, None);
    let mut pushed = start.clone();
    settle(
        &mut pushed,
        Forces {
            repel: 280,
            ..Forces::default()
        },
    );
    pushed.frame(size, 0., None, false, None);
    assert!(spread(&pulled) < spread(&start));
    assert!(spread(&pushed) > spread(&start));
    pushed.hold_scale(false);
    pushed.frame(size, 0., None, false, None);
    assert!(
        pushed
            .positions
            .iter()
            .all(|p| (p - Vec2::splat(450.)).abs().max_element() <= 432.01)
    );
    assert!(!pushed.settling());
}

#[test]
fn a_large_hub_gives_its_neighbors_room() {
    let n = 600;
    let mut scene = Scene::new(
        Graph {
            notes: (0..n).map(|i| format!("Leaf {i:03}.md")).collect(),
            links: (1..n).map(|i| (0, i)).collect(),
            ..Graph::default()
        },
        None,
    );
    settle(&mut scene, Forces::default());
    scene.frame([1000., 1000.], 0., None, false, None);
    let leaves = &scene.positions[1..];
    for (i, p) in leaves.iter().enumerate() {
        assert!(p.is_finite());
        assert!(leaves[..i].iter().all(|q| p.distance(*q) > 20.));
    }
}

#[test]
fn stable_timing_independent_of_frame_rate_and_mouse_event_count() {
    let mut a = Scene::new(graph(), None);
    let mut b = a.clone();
    let size = [1200., 800.];
    for _ in 0..40 {
        a.advance(Forces::default(), 2, true);
        b.advance(Forces::default(), 1, true);
        for _ in 0..4 {
            b.advance(Forces::default(), 0, true);
            b.frame(size, 0., Some([340., 505.]), false, None);
        }
        b.advance(Forces::default(), 1, true);
        a.frame(size, 0., None, false, None);
        b.frame(size, 0., None, false, None);
        assert_eq!(a.positions, b.positions);
    }
    assert!(!a.settling());
}

#[test]
fn galaxy_stirs_the_rim_more_than_the_center_in_graph_space() {
    // Mirrored pairs cancel the ordinary forces at the origin. The sideways
    // velocities on the x axis come from Galaxy, not the radial center pull.
    let layout = Layout {
        anchors: vec![[0., 0.], [2., 0.], [-2., 0.], [8., 0.], [-8., 0.]],
        forces: Forces::default(),
    };
    let graph = Graph {
        notes: (0..5).map(|i| format!("{i}.md")).collect(),
        ..Default::default()
    };
    let mut scene = Scene::with_layout(graph, None, Some(&layout));
    scene.advance(layout.forces, 0, true);
    assert!(scene.stir(0.25));
    let p = scene.layout().anchors;
    assert!(Vec2::from(p[0]).length() < 1e-6);
    assert!(p[1][1] > 0. && p[3][1] > 40. * p[1][1]);
    assert!(p[2][1] < 0. && p[4][1] < 40. * p[2][1]);
    assert!(!scene.settling());
}

#[test]
fn galaxy_stays_coherent_across_frame_caps_and_long_runs() {
    let mut a = Scene::new(graph(), None);
    settle(&mut a, Forces::default());
    let mut b = a.clone();
    let mean_link = |scene: &Scene| {
        let p = scene.layout().anchors;
        scene
            .graph
            .links
            .iter()
            .map(|&(i, j)| Vec2::from(p[i]).distance(p[j].into()))
            .sum::<f32>()
            / scene.graph.links.len() as f32
    };
    let initial = mean_link(&a);
    for _ in 0..10 {
        a.stir(1.);
        for _ in 0..20 {
            b.stir(0.05);
        }
    }
    for (x, y) in a.layout().anchors.iter().zip(b.layout().anchors) {
        assert!(Vec2::from(*x).distance(y.into()) < 0.001);
    }
    for _ in 0..200 {
        assert!(a.stir(3.));
        a.frame([1200., 720.], 0., None, false, None);
        assert!(
            a.positions
                .iter()
                .all(|p| (0.0..=1200.).contains(&p.x) && (0.0..=720.).contains(&p.y))
        );
        // Rotation through a corner must not make the fitted view zoom.
        let rim = a
            .positions
            .iter()
            .map(|p| p.distance(Vec2::new(600., 360.)))
            .fold(0., f32::max);
        assert!((rim - 0.48 * 720.).abs() < 0.001);
    }
    assert!(mean_link(&a) < 1.5 * initial);
}

#[test]
fn galaxy_respects_pause_drag_and_reheating() {
    let settings = Forces::default();
    let size = [1200., 720.];
    let mut scene = Scene::new(graph(), None);
    settle(&mut scene, settings);
    scene.stir(0.1);
    let frozen = scene.layout();
    scene.advance(settings, 0, false);
    assert!(!scene.stir(1.));
    assert_eq!(scene.layout(), frozen);
    scene.advance(settings, 0, true);
    scene.frame(size, 0., None, false, None);
    let point = scene.positions[0].to_array();
    scene.frame(size, 0., Some(point), true, None);
    assert!(!scene.stir(1.));
    scene.frame(size, 0., Some([760., 410.]), true, None);
    scene.frame(size, 0., None, false, None);
    assert!(!scene.stir(1.));
    settle(&mut scene, settings);
    let released = scene.positions[0];
    scene.frame(size, 0., None, false, None);
    assert_ne!(released, scene.positions[0]);
    let before = scene.positions[0];
    assert!(scene.stir(0.05));
    scene.frame(size, 0., None, false, None);
    assert!(scene.positions[0].distance(before) < 2.);
}
