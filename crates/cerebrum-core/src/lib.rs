//! Portable graph logic for Cerebrum, a live wallpaper for local Obsidian vaults.

mod links;

use std::{fs, io, path::Path};
use walkdir::WalkDir;

/// A deterministic snapshot. Indices are local to this scan. Use paths across scans.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Graph {
    /// Sorted vault-relative paths with extensions and forward slashes.
    pub notes: Vec<String>,
    /// Sorted, unique (source, destination) indices, excluding self-links.
    pub links: Vec<(usize, usize)>,
    /// Number of references without a matching note, including repetitions.
    pub unresolved: usize,
    /// Number of references with multiple possible destinations.
    pub ambiguous: usize,
}

/// Read visible Markdown files without following symbolic links inside the vault.
/// Returns an error on an invalid root, traversal failure, or unreadable note.
/// The caller can retain the previous snapshot if a refresh fails.
pub fn load_vault(root: impl AsRef<Path>) -> io::Result<Graph> {
    let root = root.as_ref();
    if !fs::symlink_metadata(root)?.is_dir() {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "expected a vault directory",
        ));
    }
    let mut graph = Graph::default();
    let entries = WalkDir::new(root)
        .follow_root_links(false)
        .into_iter()
        .filter_entry(|entry| {
            entry.depth() == 0 || !entry.file_name().as_encoded_bytes().starts_with(b".")
        });
    for entry in entries {
        let entry = entry?;
        let path = entry.path();
        if !entry.file_type().is_file()
            || !path
                .extension()
                .is_some_and(|ext| ext.eq_ignore_ascii_case("md"))
        {
            continue;
        }
        let relative = path.strip_prefix(root).expect("walk starts at root");
        let name = relative
            .to_str()
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "non-UTF-8 note path"))?;
        graph.notes.push(if cfg!(windows) {
            name.replace('\\', "/")
        } else {
            name.to_owned()
        });
    }
    graph.notes.sort_unstable();
    let index = links::Index::new(&graph.notes);
    let mut buffer = String::new();
    for (source, name) in graph.notes.iter().enumerate() {
        use io::Read;
        buffer.clear();
        fs::File::open(root.join(name))
            .and_then(|mut file| file.read_to_string(&mut buffer))
            .map_err(|err| {
                io::Error::new(err.kind(), format!("reading note {}: {err}", source + 1))
            })?;
        for result in index.targets(name, &buffer) {
            match result {
                links::Target::Found(destination) if destination != source => {
                    graph.links.push((source, destination))
                }
                links::Target::Found(_) => (),
                links::Target::Missing => graph.unresolved += 1,
                links::Target::Ambiguous => graph.ambiguous += 1,
            }
        }
    }
    graph.links.sort_unstable();
    graph.links.dedup();
    Ok(graph)
}
pub mod forces;
pub mod preset;
pub mod scene;
pub mod space;
