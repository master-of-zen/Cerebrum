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
}

#[test]
fn filters_non_note_content() {
    let dir = tempdir().unwrap();
    write(
        dir.path(),
        "Note.md",
        r#"---
info: "[[Metadata]]"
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
    fs::write(dir.path().join("bad.md"), [0xff]).unwrap();
    assert_eq!(
        load_vault(dir.path()).unwrap_err().kind(),
        std::io::ErrorKind::InvalidData
    );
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
