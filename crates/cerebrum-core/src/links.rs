use percent_encoding::percent_decode_str;
use pulldown_cmark::{Event, LinkType, Tag};
use std::collections::HashMap;
use unicode_normalization::UnicodeNormalization;

const ATTACHMENTS: &[&str] = &[
    "png", "jpg", "jpeg", "gif", "svg", "webp", "avif", "bmp", "pdf", "mp3", "m4a", "wav", "ogg",
    "flac", "mp4", "webm", "mov", "canvas", "base",
];

/// Match names regardless of case and of how accents are encoded. Files synced
/// from macOS often store an accent as a separate combining character.
fn fold(name: &str) -> String {
    let lower = name.to_lowercase();
    if lower.is_ascii() {
        lower
    } else {
        lower.nfc().collect()
    }
}

#[derive(Clone, Copy)]
pub(super) enum Target {
    Found(usize),
    Ambiguous,
    Missing,
}

#[derive(Default)]
pub(super) struct Index {
    paths: HashMap<String, Target>,
    suffixes: HashMap<String, Target>,
}

impl Index {
    pub fn new(notes: &[String]) -> Self {
        let mut index = Self::default();
        for (id, path) in notes.iter().enumerate() {
            let key = fold(&path[..path.len() - 3]);
            let insert = |map: &mut HashMap<String, Target>, key: String| {
                map.entry(key)
                    .and_modify(|value| *value = Target::Ambiguous)
                    .or_insert(Target::Found(id));
            };
            // In addition to a bare title, a wikilink can use the last few
            // folders of a note's path to disambiguate it.
            let mut suffix = key.as_str();
            while let Some((_, rest)) = suffix.split_once('/') {
                suffix = rest;
                insert(&mut index.suffixes, suffix.to_owned());
            }
            if !key.contains('/') {
                insert(&mut index.suffixes, key.clone());
            }
            insert(&mut index.paths, key);
        }
        index
    }

    pub fn target(&self, source: &str, event: &Event<'_>) -> Option<Target> {
        let Event::Start(
            Tag::Link {
                link_type,
                dest_url,
                ..
            }
            | Tag::Image {
                link_type,
                dest_url,
                ..
            },
        ) = event
        else {
            return None;
        };
        if matches!(link_type, LinkType::Email | LinkType::Autolink) {
            return None;
        }
        let wiki = matches!(link_type, LinkType::WikiLink { .. });
        // In a table the alias separator is written as \|. The parser
        // splits at the pipe, leaving the escape on the destination.
        let destination = if matches!(link_type, LinkType::WikiLink { has_pothole: true }) {
            dest_url.strip_suffix('\\').unwrap_or(dest_url)
        } else {
            dest_url
        };
        self.reference(source, destination, wiki)
    }

    /// Resolve a link destination without its alias. None means it can't be a note.
    pub fn reference(&self, source: &str, destination: &str, wiki: bool) -> Option<Target> {
        let raw = destination.split('#').next()?.trim();
        let raw = if wiki { raw } else { raw.split('?').next()? };
        if raw.starts_with("//") || raw.contains(':') {
            return None;
        }
        let decoded = if wiki {
            raw.into()
        } else {
            percent_decode_str(raw).decode_utf8().ok()?
        };
        let lower = fold(&decoded);
        let key = lower.strip_suffix(".md").unwrap_or(&lower);
        if key.is_empty() || key.ends_with('/') {
            return None;
        }
        let result = self.resolve(source, key, wiki);
        // A dotted title may itself be a note. Discard obvious media only
        // after checking for such a note (e.g. "Photo.png.md").
        if matches!(result, Target::Missing)
            && !lower.ends_with(".md")
            && key
                .rsplit_once('.')
                .is_some_and(|(_, ext)| ATTACHMENTS.contains(&ext))
        {
            return None;
        }
        Some(result)
    }

    fn resolve(&self, source: &str, key: &str, wiki: bool) -> Target {
        let relative = key.starts_with("./") || key.starts_with("../");
        let rooted = key.starts_with('/');
        let folder = source.rsplit_once('/').map_or("", |(parent, _)| parent);
        let local = || {
            let parent = fold(folder);
            let mut parts: Vec<_> = parent.split('/').filter(|part| !part.is_empty()).collect();
            for part in key.split('/') {
                match part {
                    "" | "." => (),
                    ".." => {
                        parts.pop()?;
                    }
                    name => parts.push(name),
                }
            }
            self.paths.get(&parts.join("/")).copied()
        };
        if relative {
            return local().unwrap_or(Target::Missing);
        }
        if rooted || key.contains('/') {
            let exact = self.paths.get(key.trim_start_matches('/')).copied();
            return if rooted {
                exact
            } else if wiki {
                exact.or_else(|| self.suffixes.get(key).copied())
            } else {
                // Markdown destinations are relative to the linking document.
                // Keep the vault-root fallback for exported Obsidian links.
                local().or(exact)
            }
            .unwrap_or(Target::Missing);
        }
        if !wiki && let Some(hit) = local() {
            return hit;
        }
        // A bare name is also the full path of a note at the vault root.
        // Nothing shorter could name that note, so it wins over nested ones.
        self.paths
            .get(key)
            .or_else(|| self.suffixes.get(key))
            .copied()
            .unwrap_or(Target::Missing)
    }
}
