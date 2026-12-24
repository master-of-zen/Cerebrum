use cerebrum_core::load_vault;
use std::{fs, path::Path};
use tempfile::tempdir;

fn write(root: &Path, path: &str, body: &str) {
    let path = root.join(path);
    fs::create_dir_all(path.parent().unwrap()).unwrap();
    fs::write(path, body).unwrap();
}

#[test]
fn sample_has_exact_expected_edges_and_an_isolated_moon() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../examples/vault");
    let graph = load_vault(root).unwrap();
    assert_eq!(
        graph.notes,
        [
            "Moon.md",
            "Observatory.md",
            "Sky/Orion.md",
            "Sky/Sirius.md",
            "Star Chart.md"
        ]
    );
    assert_eq!(graph.links, [(1, 2), (1, 4), (2, 3), (4, 2), (4, 3)]);
    assert_eq!((graph.unresolved, graph.ambiguous), (0, 0));
}

#[test]
fn empty_vault_and_invalid_roots_are_distinct() {
    let dir = tempdir().unwrap();
    assert!(load_vault(dir.path()).unwrap().notes.is_empty());
    assert!(load_vault(dir.path().join("missing")).is_err());
    write(dir.path(), "file.md", "");
    assert!(load_vault(dir.path().join("file.md")).is_err());
}

#[test]
fn references_and_edges_have_different_counts() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    write(
        root,
        "A.md",
        "[[A]] [[B]] [[B.md|alias]] ![[B#^block]] [[Missing]] [[Missing]] [[Twin]] [[x/Twin]]",
    );
    write(root, "B.md", "[[a]]");
    write(root, "x/Twin.md", "");
    write(root, "y/Twin.md", "");
    let graph = load_vault(root).unwrap();
    assert_eq!(graph.links, [(0, 1), (0, 2), (1, 0)]);
    assert_eq!((graph.unresolved, graph.ambiguous), (2, 1));
    let (indexed, notes) = cerebrum_core::load_indexed_vault(root).unwrap();
    assert_eq!(indexed, graph);
    assert_eq!((notes[0].unresolved, notes[0].ambiguous), (2, 1));
    assert!(
        notes[1..]
            .iter()
            .all(|n| n.unresolved == 0 && n.ambiguous == 0)
    );
}

#[test]
fn filters_non_note_content() {
    let dir = tempdir().unwrap();
    write(
        dir.path(),
        "Note.md",
        r#"---
info: "See [[Metadata]]"
nested: [[Metadata]]
---

`[[Example]]` <!-- [[HTML comment]] -->
[URL](https://example.org/page.md) ![[sun.png]] [PDF](file.pdf)
[[#Section]] [local](#here) #tag

```text
[[Example]]
```
"#,
    );
    let graph = load_vault(dir.path()).unwrap();
    assert_eq!((graph.unresolved, graph.ambiguous), (0, 0));
    assert!(graph.links.is_empty());
}

#[test]
fn property_values_link_notes_in_both_scans() {
    let dir = tempdir().unwrap();
    write(
        dir.path(),
        "A.md",
        "---\nup: \"[[B]]\"\nrelated:\n  - \"[[c#Part|alias]]\"\n  - \"[[Missing]]\"\n  - \"[[A]]\"\n---\n[[B]]",
    );
    write(dir.path(), "B.md", "text\n\n---\nup: \"[[C]]\"\n---\n");
    write(
        dir.path(),
        "C.md",
        "---\nbroken: [\nup: \"[[A]]\"\n---\n[[B]]",
    );
    let (graph, notes) = cerebrum_core::load_indexed_vault(dir.path()).unwrap();
    assert!(graph.links.contains(&(0, 1)) && graph.links.contains(&(0, 2)));
    assert!(graph.links.contains(&(2, 1)), "bad YAML keeps body links");
    assert_eq!((notes[0].unresolved, notes[0].ambiguous), (1, 0));
    assert_eq!(load_vault(dir.path()).unwrap(), graph);
}

#[test]
fn a_bare_name_prefers_the_note_at_the_vault_root() {
    let dir = tempdir().unwrap();
    write(dir.path(), "A/Note.md", "");
    write(dir.path(), "A/Src.md", "[[Note]] [[A/Note]]");
    write(dir.path(), "B/Src.md", "[local](Note.md)");
    write(dir.path(), "Note.md", "");
    let graph = load_vault(dir.path()).unwrap();
    assert_eq!(graph.links, [(1, 0), (1, 3), (2, 3)]);
    assert_eq!((graph.unresolved, graph.ambiguous), (0, 0));
}

#[test]
fn composed_and_decomposed_accents_name_the_same_note() {
    let dir = tempdir().unwrap();
    write(
        dir.path(),
        "Cafe\u{301}/Re\u{301}sume\u{301}.md",
        "[[E\u{301}te\u{301}]]",
    );
    write(
        dir.path(),
        "Src.md",
        "[[Résumé]] [x](Caf%C3%A9/R%C3%A9sum%C3%A9.md) [[CAFÉ/RÉSUMÉ]]",
    );
    write(dir.path(), "Été.md", "");
    let graph = load_vault(dir.path()).unwrap();
    assert_eq!(graph.links, [(0, 2), (1, 0)]);
    assert_eq!((graph.unresolved, graph.ambiguous), (0, 0));
}

#[test]
fn obsidian_comments_hide_links_in_both_scans() {
    let dir = tempdir().unwrap();
    write(
        dir.path(),
        "A.md",
        "%% [[B]] %% `%%` [[C]]\n\n%% hidden\n\n[b](B.md) ![[Missing]]\n%% [[D]]",
    );
    for name in ["B.md", "C.md", "D.md"] {
        write(dir.path(), name, "");
    }
    let graph = load_vault(dir.path()).unwrap();
    assert_eq!(graph.links, [(0, 2), (0, 3)]);
    assert_eq!(graph.unresolved, 0);
    assert_eq!(
        cerebrum_core::load_indexed_vault(dir.path()).unwrap().0,
        graph
    );
}

#[test]
fn nested_markdown_links_prefer_the_source_folder_while_wikilinks_use_the_root() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    write(
        root,
        "Area/Here.md",
        "[nearby](Notes/Post.md?view=full#body)",
    );
    write(root, "Area/Notes/Post.md", "");
    write(root, "Area/Wiki.md", "[[Notes/Post]]");
    write(root, "Notes/Post.md", "");
    let graph = load_vault(root).unwrap();
    assert_eq!(graph.links, [(0, 1), (2, 3)]);
    assert_eq!(graph.unresolved, 0);
}

#[test]
fn short_wikilinks_match_whole_folders_and_respect_explicit_paths() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    write(
        root,
        "A.md",
        "[[2024/Plan#Notes|prior]] [[2025/Plan]] [[2026/Plan]]
        [[024/Plan]] [[/2024/Plan]] [[./2024/Plan]] [local](2024/Plan.md)",
    );
    for path in [
        "2026/Plan.md",
        "Archive/2024/Plan.md",
        "Archive/2025/Plan.md",
        "Work/2025/Plan.md",
        "Work/2026/Plan.md",
    ] {
        write(root, path, "");
    }
    let graph = load_vault(root).unwrap();
    let links: Vec<_> = graph
        .links
        .iter()
        .map(|&(a, b)| (graph.notes[a].as_str(), graph.notes[b].as_str()))
        .collect();
    assert_eq!(
        links,
        [("A.md", "2026/Plan.md"), ("A.md", "Archive/2024/Plan.md")]
    );
    assert_eq!((graph.unresolved, graph.ambiguous), (4, 1));
    assert_eq!(cerebrum_core::load_indexed_vault(root).unwrap().0, graph);
}

#[test]
fn table_aliases_link_notes_and_email_autolinks_do_not() {
    let dir = tempdir().unwrap();
    write(
        dir.path(),
        "A.md",
        r"| Name | Contact |
|---|---|
| [[B\|a label]] | <hello@example.org> |
| ![[C.md\|embed]] | <missing@example.org> |",
    );
    for name in ["B.md", "C.md", "hello@example.org.md"] {
        write(dir.path(), name, "");
    }
    let graph = load_vault(dir.path()).unwrap();
    assert_eq!(graph.links, [(0, 1), (0, 2)]);
    assert_eq!((graph.unresolved, graph.ambiguous), (0, 0));
}

#[test]
fn escaped_comment_markers_do_not_hide_following_links() {
    let dir = tempdir().unwrap();
    write(dir.path(), "A.md", r"\%% [[B]] \%% [[C]] %% [[Missing]] %%");
    write(dir.path(), "B.md", "");
    write(dir.path(), "C.md", "");
    let graph = load_vault(dir.path()).unwrap();
    assert_eq!(graph.links, [(0, 1), (0, 2)]);
    assert_eq!(graph.unresolved, 0);
    assert_eq!(
        cerebrum_core::load_indexed_vault(dir.path()).unwrap().0,
        graph
    );
}

#[test]
fn relative_paths_unicode_and_encoded_names() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    write(
        root,
        "Data/Start.md",
        "[up](../Blue%20Sky.md#title) [[./Київ]] [a](../../Blue%20Sky.md) [[/Data/Start]]",
    );
    write(root, "Data/Київ.MD", "[[BLUE SKY]]");
    write(root, "Blue Sky.md", "");
    let graph = load_vault(root).unwrap();
    assert_eq!(graph.links, [(1, 0), (1, 2), (2, 0)]);
    assert_eq!(graph.unresolved, 1);
}

#[test]
fn skips_hidden_paths_and_leaves_input_unchanged() {
    let dir = tempdir().unwrap();
    let root = dir.path();
    for path in [
        ".obsidian/Config.md",
        "Docs/.secret.md",
        "Docs/.trash/Trash.md",
        "image.png",
        "Visible.md",
    ] {
        write(root, path, "[[Visible]]");
    }
    let before = fs::metadata(root.join("Visible.md"))
        .unwrap()
        .modified()
        .unwrap();
    let graph = load_vault(root).unwrap();
    assert_eq!(graph.notes, ["Visible.md"]);
    assert_eq!(
        fs::read_to_string(root.join("Visible.md")).unwrap(),
        "[[Visible]]"
    );
    assert_eq!(
        fs::metadata(root.join("Visible.md"))
            .unwrap()
            .modified()
            .unwrap(),
        before
    );
    assert_eq!(graph, load_vault(root).unwrap());
}

#[cfg(unix)]
#[test]
fn never_descends_into_symlinks() {
    use std::os::unix::fs::symlink;
    let dir = tempdir().unwrap();
    let other = tempdir().unwrap();
    write(other.path(), "Outside.md", "[[No]]");
    symlink(other.path(), dir.path().join("alias")).unwrap();
    symlink(other.path().join("Outside.md"), dir.path().join("link.md")).unwrap();
    symlink(dir.path(), dir.path().join("loop")).unwrap();
    assert!(load_vault(dir.path()).unwrap().notes.is_empty());
    assert!(load_vault(dir.path().join("alias")).is_err());
}

#[test]
fn rejects_invalid_utf8_instead_of_returning_a_partial_snapshot() {
    let dir = tempdir().unwrap();
    fs::create_dir(dir.path().join("Private")).unwrap();
    fs::write(dir.path().join("Private/bad.md"), [0xff]).unwrap();
    let error = load_vault(dir.path()).unwrap_err();
    assert_eq!(error.kind(), std::io::ErrorKind::InvalidData);
    assert_eq!(
        cerebrum_core::unreadable_note(&error),
        Some("Private/bad.md")
    );
    assert!(!error.to_string().contains("Private"));
    assert!(!error.to_string().contains("bad.md"));
}

#[test]
fn embeds_and_dotted_titles_resolve_to_existing_notes() {
    let dir = tempdir().unwrap();
    write(
        dir.path(),
        "A.md",
        "![[B#^block]] [[Version 1.2]] ![[cover.png]]",
    );
    write(dir.path(), "B.md", "");
    write(dir.path(), "Version 1.2.md", "");
    write(dir.path(), "cover.png", "");
    let graph = load_vault(dir.path()).unwrap();
    assert_eq!(graph.notes.len(), 3);
    assert_eq!(graph.links, [(0, 1), (0, 2)]);
    assert_eq!(graph.unresolved, 0);
}
