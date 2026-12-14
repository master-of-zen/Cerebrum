use cerebrum_core::{
    Graph,
    forces::Forces,
    scene::{Scene, Transition},
    space::Camera,
};
use glam::Vec2;

fn notes() -> Graph {
    Graph {
        notes: ["A.md", "B.md", "C.md", "D.md", "E.md"]
            .map(str::to_owned)
            .to_vec(),
        links: vec![(0, 1), (1, 2), (3, 4)],
        ..Default::default()
    }
}

#[test]
fn shared_layout_contains_only_graph_space_and_rebuilds_depth() {
    let mut source = Scene::new(notes(), None);
    let forces = Forces {
        repel: 150,
        ..Default::default()
    };
    source.advance(forces, 160, true);
    let size = [1200., 800.];
    source.frame(size, 0., None, false, None);
    let initial = source.positions.clone();
    source.frame(size, 0., Some(initial[0].into()), true, None);
    source.frame(size, 0., Some([500., 610.]), true, None);
    assert!(!source.at_rest());
    source.frame(size, 0., None, false, None);
    assert!(!source.at_rest());
    source.advance(forces, 160, true);
    assert!(source.at_rest());
    source.frame(size, 0., None, false, None);
    assert_ne!(initial, source.positions);
    let resting = source.positions.clone();
    source.flat.pan = Vec2::new(-80., 120.);
    source.flat.zoom = 1.6;
    source.node_scale = 2.;
    let snapshot = source.layout();
    let mut other = Scene::with_layout(notes(), None, Some(&snapshot));
    assert!(!other.advance(forces, 2, true));
    other.frame(size, 0., None, false, None);
    assert_eq!(other.positions, resting);
    assert_eq!(other.node_scale, 1.);
    let camera = Some(Camera {
        yaw: 0.33,
        pitch: -0.41,
        zoom: 1.,
    });
    source.frame(size, 0., None, false, camera);
    other.frame(size, 0., None, false, camera);
    assert_eq!(other.positions, source.positions);
    assert_eq!(other.depth, source.depth);
    other.advance(Forces::default(), 45, true);
    assert_ne!(other.layout(), source.layout());
    assert_eq!(source.layout(), snapshot);
}

#[test]
fn invalid_or_mismatched_coordinates_fall_back_to_a_fresh_layout() {
    let cold = Scene::new(notes(), None);
    for value in [f32::INFINITY, f32::NAN, f32::MAX] {
        let mut invalid = cold.layout();
        invalid.anchors[0][1] = value;
        assert!(!invalid.valid_for(5));
        assert_eq!(
            Scene::with_layout(notes(), None, Some(&invalid)).layout(),
            cold.layout()
        );
    }
    let mut short = cold.layout();
    short.anchors.pop();
    assert!(!short.valid_for(5));
    let mut invalid = cold.layout();
    invalid.forces.repel = 0;
    assert!(!invalid.valid_for(5));
}

#[test]
fn additions_include_internal_reverse_and_cross_group_links_after_reindexing() {
    let old = Scene::new(notes(), None);
    let mut graph = notes();
    graph.notes.insert(0, "0.md".into());
    graph.links = vec![(1, 2), (1, 3), (1, 4), (2, 1), (2, 3), (4, 5)];
    let mut next = Scene::new(graph, Some(&old));
    let change = Transition::new(old, &mut next);
    assert_eq!(change.added_links, [1, 2, 3]);
    assert!(change.removed_links.is_empty());
}
