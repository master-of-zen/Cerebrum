use cerebrum_core::{Graph, load_vault, scene::Scene, space::Camera};
use std::path::Path;

fn sample() -> Scene {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../examples/vault");
    Scene::new(load_vault(root).unwrap(), None)
}

#[test]
fn switching_views_preserves_layout_and_topology() {
    let mut scene = sample();
    let size = [1300., 700.];
    scene.frame(size, 0., None, false, None);
    let initial = scene.positions.clone();
    for yaw in [0., 0.5, 1.5, 3.] {
        for zoom in [0.45, 1., 2., 4.] {
            scene.frame(
                size,
                0.,
                None,
                false,
                Some(Camera {
                    yaw,
                    pitch: 0.3,
                    zoom,
                }),
            );
            assert_ne!(initial, scene.positions);
            assert!(scene.positions.iter().all(|p| p.is_finite()));
            assert!(scene.depth.iter().all(|z| (0.0..=4.).contains(z)));
        }
    }
    scene.frame(size, 0., None, false, None);
    assert_eq!(initial, scene.positions);
    assert_eq!(scene.graph.links.len(), 5);
}

#[test]
fn constellation_fits_narrow_and_wide_views_without_cancelling_zoom() {
    let mut scene = sample();
    for size in [[495., 250.], [360., 640.], [1920., 1080.]] {
        for angle in 0..36 {
            let camera = Camera {
                yaw: angle as f32 * 0.175,
                pitch: 0.2,
                zoom: 1.,
            };
            scene.frame(size, 0., None, false, Some(camera));
            for p in &scene.positions {
                assert!((0.04..0.96).contains(&(p.x / size[0])));
                assert!((0.04..0.96).contains(&(p.y / size[1])));
            }
        }
        scene.frame(
            size,
            0.,
            None,
            false,
            Some(Camera {
                yaw: 0.,
                pitch: 0.,
                zoom: 2.,
            }),
        );
        assert!(
            scene
                .positions
                .iter()
                .any(|p| p.x < 0. || p.y < 0. || p.x > size[0] || p.y > size[1])
        );
    }
}

#[test]
fn picking_follows_visual_size_without_moving_nodes() {
    let mut scene = sample();
    let size = [1200., 800.];
    scene.frame(size, 0., None, false, None);
    let positions = scene.positions.clone();
    let node = positions[0];
    let pointer = Some([node.x + scene.radius(0) * 1.5 + 6., node.y]);
    scene.frame(size, 0., pointer, false, None);
    assert_eq!(scene.focus, None);
    scene.node_scale = 2.;
    scene.frame(size, 0., pointer, false, None);
    assert_eq!(scene.focus, Some(0));
    assert_eq!(scene.positions, positions);
}

#[test]
fn dragging_and_releasing_does_not_modify_the_graph() {
    let mut scene = sample();
    let size = [1200., 800.];
    scene.frame(size, 0., None, false, None);
    let initial = scene.positions.clone();
    scene.frame(size, 0., Some(initial[1].to_array()), true, None);
    scene.frame(size, 0., Some([200., 190.]), true, None);
    assert_eq!(scene.focus, Some(1));
    assert_eq!(scene.positions[1].to_array(), [200., 190.]);
    scene.frame(size, 0., None, false, None);
    assert_eq!(initial, scene.positions);
    assert_eq!(scene.focus, None);
}

#[test]
fn empty_and_single_note_scenes_are_centered_and_safe() {
    for n in 0..=1 {
        let mut scene = Scene::new(
            Graph {
                notes: vec!["a.md".to_owned(); n],
                ..Default::default()
            },
            None,
        );
        for camera in [
            None,
            Some(Camera {
                yaw: 1.,
                pitch: 1.,
                zoom: 1.,
            }),
        ] {
            scene.frame([800., 600.], 1., None, false, camera);
            assert_eq!(scene.positions.len(), n);
            assert!(scene.positions.iter().all(|p| p.to_array() == [400., 300.]));
        }
    }
}

#[test]
fn retained_notes_start_at_their_visible_positions_even_after_reindexing() {
    use cerebrum_core::scene::Transition;
    for camera in [
        None,
        Some(Camera {
            yaw: 0.6,
            pitch: 0.,
            zoom: 1.,
        }),
    ] {
        let mut old = sample();
        let size = [1200., 740.];
        old.frame(size, 1.5, None, false, camera);
        let before = old.positions.clone();
        let graph = Graph {
            notes: vec![
                "A.md".into(),
                "Moon.md".into(),
                "Observatory.md".into(),
                "Sky/Orion.md".into(),
            ],
            links: vec![(0, 1), (2, 3)],
            ..Default::default()
        };
        let mut next = Scene::new(graph, Some(&old));
        next.frame(size, 1.5, None, false, camera);
        let after = next.positions.clone();
        let mut change = Transition::new(old, &mut next);
        assert_eq!(change.added_links, [0]);
        assert_eq!(change.removed, [3, 4]);
        assert_eq!(change.removed_links, [(2, 5), (3, 4), (5, 3), (5, 4)]);
        assert_eq!(change.project(&mut next, size, 1.5, camera, 0.), 0.);
        assert_eq!(next.positions[1..], before[..3]);
        assert_eq!(next.positions[0], before[0]);
        assert_eq!(change.project(&mut next, size, 1.5, camera, 0.5), 0.5);
        assert!(next.positions[1].distance(before[0].lerp(after[1], 0.5)) < 0.001);
        assert_eq!(change.project(&mut next, size, 1.5, camera, 1.), 1.);
        assert_eq!(next.positions, after);
    }
}

#[test]
fn dragging_survives_an_unrelated_file_addition() {
    use cerebrum_core::scene::Transition;
    let mut old = sample();
    let size = [1200., 740.];
    old.frame(size, 0., None, false, None);
    old.frame(size, 0., Some(old.positions[2].to_array()), true, None);
    let mut graph = old.graph.clone();
    graph.notes.insert(0, "A.md".into());
    for (i, j) in &mut graph.links {
        *i += 1;
        *j += 1;
    }
    let mut next = Scene::new(graph, Some(&old));
    let mut change = Transition::new(old, &mut next);
    change.project(&mut next, size, 0., None, 0.4);
    next.interact(size, Some([300., 300.]), true);
    assert_eq!(next.focus, Some(3));
    assert_eq!(next.positions[3].to_array(), [300., 300.]);
}
