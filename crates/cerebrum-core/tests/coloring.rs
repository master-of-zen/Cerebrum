use cerebrum_core::{
    Graph,
    coloring::{By, Coloring, Group, Mode, Paint, Palette},
    load_indexed_vault, load_vault,
};
use std::fs;
use tempfile::tempdir;

fn group(query: &str, color: &str) -> Group {
    Group {
        query: query.into(),
        color: color.into(),
        enabled: true,
    }
}

fn rules(queries: &[&str]) -> Coloring {
    let shades = [
        "#20BEA7", "#feac49", "#c4a2fa", "#7bc2f6", "#000000", "#ff0000",
    ];
    Coloring {
        mode: Mode::Groups,
        groups: queries
            .iter()
            .zip(shades)
            .map(|(q, c)| group(q, c))
            .collect(),
        ..Default::default()
    }
}

fn paint(notes: &[(&str, &str)], setting: &Coloring, names: bool) -> Paint {
    let dir = tempdir().unwrap();
    for (name, content) in notes {
        let path = dir.path().join(format!("{name}.md"));
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, content).unwrap();
    }
    let (graph, metadata) = load_indexed_vault(dir.path()).unwrap();
    assert_eq!(graph, load_vault(dir.path()).unwrap());
    let mut degrees = vec![0; graph.notes.len()];
    for &(a, b) in &graph.links {
        degrees[a] += 1;
        degrees[b] += 1;
    }
    setting.paint(&graph, &metadata, &degrees, names)
}

#[test]
fn off_and_stable_folder_colors_survive_unrelated_changes() {
    let mut coloring = Coloring::default();
    let files = [
        ("Area/A", ""),
        ("Area/Nested/B", ""),
        ("Books/A", ""),
        ("Z", ""),
    ];
    assert_eq!(paint(&files, &coloring, true), Paint::default());
    coloring.mode = Mode::Automatic;
    let original = paint(&files, &coloring, true);
    assert_eq!(original.stats.matched, 3);
    assert_eq!(original.stats.categories, 2);
    assert_eq!(original.stats.legend[0].count, 2);
    assert_eq!(original.stats.legend[0].name, "Area");
    assert_eq!(original.colors[0], original.colors[1]);
    assert_ne!(original.colors[1], original.colors[2]);
    assert_eq!(original.colors[3], None);
    let mut extra = files.to_vec();
    extra.push(("AAA/Extra", ""));
    let next = paint(&extra, &coloring, false);
    assert_eq!(&next.colors[1..], original.colors);
    assert!(next.stats.legend.is_empty());
    coloring.palette = Palette::Ink;
    assert_ne!(paint(&files, &coloring, false).colors, original.colors);
}

#[test]
fn link_count_bands_are_distinct_and_the_legend_is_bounded() {
    let graph = Graph {
        notes: (0..140).map(|i| format!("Area {i}/Note.md")).collect(),
        ..Default::default()
    };
    let mut setting = Coloring {
        mode: Mode::Automatic,
        ..Default::default()
    };
    let folders = setting.paint(&graph, &[], &[], true);
    assert_eq!(folders.stats.categories, 140);
    assert_eq!(folders.stats.legend.len(), 120);
    setting.by = By::Links;
    let links = setting.paint(&graph, &[], &[0, 1, 2, 5, 6, 15, 16, 99], true);
    assert_eq!(links.stats.categories, 5);
    assert_eq!(links.colors[2], links.colors[3]);
    assert_eq!(links.colors[4], links.colors[5]);
    assert_eq!(links.colors[6], links.colors[7]);
    assert_eq!(
        links
            .colors
            .into_iter()
            .flatten()
            .collect::<std::collections::HashSet<_>>()
            .len(),
        5
    );
}

#[test]
fn inactive_drafts_do_not_block_saving_or_disable_validation_of_colors() {
    let mut setting = rules(&["tag:", "links:0"]);
    assert!(setting.validate().is_err());
    setting.groups[0].enabled = false;
    assert!(setting.validate().is_ok());
    setting.groups[0].enabled = true;
    setting.mode = Mode::Off;
    assert!(setting.validate().is_ok());
    setting.groups[0].color = "red".to_owned();
    assert!(setting.validate().is_err());
}

#[test]
fn first_match_wins_and_can_be_disabled_or_reordered() {
    let notes = [
        ("Daily Notes/A", "#Work/Active"),
        ("Daily Notes/B", ""),
        ("Home/A", "#home"),
        ("Z", ""),
    ];
    let mut setting = rules(&["tag:#WORK", "path:\"daily notes/\"", "file:A.md"]);
    let first = paint(&notes, &setting, false);
    assert_eq!(
        first.colors,
        [Some(0x20bea7), Some(0xfeac49), Some(0xc4a2fa), None]
    );
    assert_eq!(first.stats.counts, [1, 1, 1]);
    setting.groups.swap(0, 1);
    assert_eq!(paint(&notes, &setting, true).stats.counts, [2, 0, 1]);
    setting.groups[0].enabled = false;
    assert_eq!(paint(&notes, &setting, true).stats.counts, [0, 1, 1]);
    setting.mode = Mode::Off;
    assert_eq!(paint(&notes, &setting, true), Paint::default());
}

#[test]
fn tags_include_frontmatter_and_prose_but_exclude_code_fragments_and_escapes() {
    let notes = [
        (
            "A",
            "---\ntags: [Work/Active, second]\ntitle: '#fake'\n---\n# Foo\n#last",
        ),
        ("B", "---\ntags:\n - abc/work\n - second\n---\n**#Київ**"),
        ("C", "(#work) #123 #workshop"),
        (
            "D",
            "[[A#work]] https://test/#work `#work` \\#work\n```\n#work\n```\n%% #work %%",
        ),
        ("E", "#abc/work"),
        ("F", "---\nstatus: [broken\n---\n#Work/test [[A]]"),
    ];
    let set = rules(&["tag:#work", "#київ", "tag:abc"]);
    assert_eq!(paint(&notes, &set, false).stats.counts, [3, 1, 1]);
    assert_eq!(
        paint(
            &notes,
            &rules(&["#second", "#last", "#workshop", "#fake"]),
            false
        )
        .stats
        .counts,
        [2, 0, 1, 0]
    );
    let auto = Coloring {
        mode: Mode::Automatic,
        by: By::Tag,
        ..Default::default()
    };
    let output = paint(&notes, &auto, true);
    assert_eq!(output.stats.matched, 5);
    assert!(output.stats.legend.iter().any(|s| s.name == "#work/active"));
    assert_eq!(output.colors[1], output.colors[4]);
    assert_eq!(output.colors[3], None);
}

#[test]
fn typed_properties_lists_presence_null_and_invalid_yaml() {
    let notes = [
        (
            "A",
            "\u{feff}---\r\nStatus: In progress\r\nrating: 4.5\r\npinned: true\r\n---\r\n[[B]]",
        ),
        ("B", "---\nstatus: [Done, Backlog]\n---\n"),
        ("C", "---\nstatus: # pending\n---\n"),
        ("D", "---\nstatus: \"\"\n---\n"),
        ("E", "---\nstatus: []\n---\n"),
        ("F", "---\nstatus: [unfinished\n---\n[[A]]"),
    ];
    let set = rules(&[
        "[status:\"IN PROGRESS\"] [rating:>=4] [pinned:true]",
        "[status:later OR backlog]",
        "[status:null]",
        "[status:\"\"]",
        "[status]",
        "links:1",
    ]);
    let p = paint(&notes, &set, true);
    assert_eq!(p.stats.counts, [1, 1, 1, 1, 1, 1]);
    assert_eq!(p.colors[4], Some(0));
    let auto = Coloring {
        mode: Mode::Automatic,
        by: By::Property,
        property: "STATUS".into(),
        ..Default::default()
    };
    let auto = paint(&notes, &auto, true);
    assert_eq!(auto.stats.matched, 2);
    assert!(auto.stats.legend.iter().any(|s| s.name == "done"));
}

#[test]
fn logical_operators_and_negation_respect_nested_tag_boundaries() {
    let notes = [
        ("A/One", "#Work"),
        ("A/Two", "#work/a"),
        ("B/One", "#play"),
        ("C/Other", "#cowork"),
    ];
    let set = rules(&[
        "(tag:#work OR #play) -file:Two",
        "path:a/ tag:work",
        "links:0",
    ]);
    assert_eq!(paint(&notes, &set, false).stats.counts, [2, 1, 1]);
}

#[test]
fn bad_queries_do_not_mask_valid_groups_or_panic() {
    let notes = [("A", "#test")];
    for query in [
        "",
        "tag:#",
        "tag:#1984",
        "[status:]",
        "[x:ok OR OR b]",
        "path:\"a",
        "path:",
        "[broken",
        "(",
        ")",
        "links:>NaN",
        "unknown:1",
        "file:A OR",
        "-",
    ] {
        let set = rules(&[query, "#test"]);
        assert!(set.validate().is_err(), "{query}");
        let p = paint(&notes, &set, false);
        assert!(p.stats.errors[0].is_some(), "{query}");
        assert_eq!(p.stats.counts, [0, 1]);
    }
    let mut set = rules(&["#test"]);
    set.groups[0].color = "#ff123q".into();
    assert!(set.validate().is_err());
    set.groups = vec![group("#test", "#112233"); 33];
    assert!(set.validate().is_err());
}

#[test]
fn communities_separate_two_dense_groups_joined_by_one_link_and_leave_orphans_alone() {
    let mut graph = Graph {
        notes: (0..11).map(|i| format!("{i}.md")).collect(),
        ..Default::default()
    };
    for base in [0, 5] {
        for i in base..base + 5 {
            for j in i + 1..base + 5 {
                graph.links.push((i, j));
            }
        }
    }
    graph.links.push((2, 7));
    let coloring = Coloring {
        mode: Mode::Automatic,
        by: By::Community,
        ..Default::default()
    };
    let p = coloring.paint(&graph, &[], &[], false);
    assert_eq!(p.stats.categories, 2);
    assert!(p.colors[..5].iter().all(|v| *v == p.colors[0]));
    assert!(p.colors[5..10].iter().all(|v| *v == p.colors[5]));
    assert_ne!(p.colors[0], p.colors[5]);
    assert_eq!(p.colors[10], None);
}
