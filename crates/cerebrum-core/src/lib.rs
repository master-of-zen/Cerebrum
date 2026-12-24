//! Portable graph logic for Cerebrum, a live wallpaper for local Obsidian vaults.

mod links;
mod metadata;

pub use metadata::NoteMetadata;
use pulldown_cmark::{Options, Parser};
use std::{
    fmt, fs, io,
    path::{Path, PathBuf},
};
use walkdir::{DirEntry, WalkDir};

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

// Default error messages (including the scanner's stderr) must not reveal
// filenames. A local editor can explicitly ask for the affected note.
#[derive(Debug)]
struct NoteReadError {
    number: usize,
    path: String,
    error: io::Error,
}

impl fmt::Display for NoteReadError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "reading note {}: {}", self.number, self.error)
    }
}

impl std::error::Error for NoteReadError {}

/// The vault-relative name, if this scan failed while reading a specific note.
pub fn unreadable_note(error: &io::Error) -> Option<&str> {
    let failure = error.get_ref()?.downcast_ref::<NoteReadError>()?;
    Some(&failure.path)
}

/// Read visible Markdown files without following symbolic links inside the vault.
/// Returns an error on an invalid root, traversal failure, or unreadable note.
/// The caller can retain the previous snapshot if a refresh fails.
pub fn load_vault(root: impl AsRef<Path>) -> io::Result<Graph> {
    read_vault(root.as_ref(), false).map(|(graph, _)| graph)
}

/// Collect color inputs and reference counts in the same pass as links. This note-ordered
/// index stays in the worker, outside layout snapshots and the rendering API.
pub fn load_indexed_vault(root: impl AsRef<Path>) -> io::Result<(Graph, Vec<NoteMetadata>)> {
    read_vault(root.as_ref(), true)
}

/// Visible folders in the order they are scanned, starting with the root itself.
/// A watcher needs exactly these to notice every change that affects the graph.
pub fn folders(root: &Path) -> impl Iterator<Item = io::Result<PathBuf>> + use<> {
    visible(root).filter_map(|entry| match entry {
        Ok(entry) if entry.file_type().is_dir() => Some(Ok(entry.into_path())),
        Ok(_) => None,
        Err(error) => Some(Err(error.into())),
    })
}

fn visible(root: &Path) -> impl Iterator<Item = walkdir::Result<DirEntry>> + use<> {
    WalkDir::new(root)
        .follow_root_links(false)
        .into_iter()
        .filter_entry(|entry| {
            entry.depth() == 0 || !entry.file_name().as_encoded_bytes().starts_with(b".")
        })
}

fn read_vault(root: &Path, indexed: bool) -> io::Result<(Graph, Vec<NoteMetadata>)> {
    if !fs::symlink_metadata(root)?.is_dir() {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            "expected a vault directory",
        ));
    }
    let mut graph = Graph::default();
    for entry in visible(root) {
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
    let options = Options::ENABLE_WIKILINKS | Options::ENABLE_YAML_STYLE_METADATA_BLOCKS;
    let mut metadata = Vec::new();
    let mut buffer = String::new();
    for (source, name) in graph.notes.iter().enumerate() {
        use io::Read;
        buffer.clear();
        fs::File::open(root.join(name))
            .and_then(|mut file| file.read_to_string(&mut buffer))
            .map_err(|error| {
                io::Error::new(
                    error.kind(),
                    NoteReadError {
                        number: source + 1,
                        path: name.clone(),
                        error,
                    },
                )
            })?;
        let text = buffer.strip_prefix('\u{feff}').unwrap_or(&buffer);
        let mut note = metadata::Reader::default();
        let before = (graph.unresolved, graph.ambiguous);
        let mut record = |target| match target {
            links::Target::Found(destination) if destination != source => {
                graph.links.push((source, destination))
            }
            links::Target::Found(_) => (),
            links::Target::Missing => graph.unresolved += 1,
            links::Target::Ambiguous => graph.ambiguous += 1,
        };
        // Comments and property links are the only metadata a plain scan needs.
        let observed = indexed || text.starts_with("---") || text.contains("%%");
        for (event, range) in Parser::new_ext(text, options).into_offset_iter() {
            if observed && note.observe(&event, text, range, indexed) {
                continue;
            }
            if let Some(target) = index.target(name, &event) {
                record(target);
            }
        }
        note.property_links()
            .filter_map(|link| index.reference(name, link, true))
            .for_each(record);
        if indexed {
            let mut record = note.finish();
            record.unresolved = graph.unresolved - before.0;
            record.ambiguous = graph.ambiguous - before.1;
            metadata.push(record);
        }
    }
    graph.links.sort_unstable();
    graph.links.dedup();
    Ok((graph, metadata))
}
pub mod coloring;
pub mod forces;
pub mod preset;
pub mod scene;
pub mod space;
