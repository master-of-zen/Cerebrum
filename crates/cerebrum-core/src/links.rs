use percent_encoding::percent_decode_str;
use pulldown_cmark::{Event, LinkType, Options, Parser, Tag};
use std::collections::HashMap;

const ATTACHMENTS: &[&str] = &[
    "png", "jpg", "jpeg", "gif", "svg", "webp", "avif", "bmp", "pdf", "mp3", "m4a", "wav", "ogg",
    "flac", "mp4", "webm", "mov", "canvas", "base",
];

#[derive(Clone, Copy)]
pub(super) enum Target {
    Found(usize),
    Ambiguous,
    Missing,
}

#[derive(Default)]
pub(super) struct Index {
    paths: HashMap<String, Target>,
    names: HashMap<String, Target>,
}

impl Index {
    pub fn new(notes: &[String]) -> Self {
        let mut index = Self::default();
        for (id, path) in notes.iter().enumerate() {
            let key = path[..path.len() - 3].to_lowercase();
            let name = key.rsplit('/').next().unwrap().to_owned();
            for (map, key) in [(&mut index.paths, key), (&mut index.names, name)] {
                map.entry(key)
                    .and_modify(|value| *value = Target::Ambiguous)
                    .or_insert(Target::Found(id));
            }
        }
        index
    }

    pub fn targets<'a>(
        &'a self,
        source: &'a str,
        text: &'a str,
    ) -> impl Iterator<Item = Target> + 'a {
        let options = Options::ENABLE_WIKILINKS | Options::ENABLE_YAML_STYLE_METADATA_BLOCKS;
        Parser::new_ext(text, options).filter_map(move |event| {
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
            let wiki = matches!(link_type, LinkType::WikiLink { .. });
            let raw = dest_url.split('#').next()?.trim();
            if raw.starts_with("//") || raw.contains(':') {
                return None;
            }
            let decoded = if wiki {
                raw.into()
            } else {
                percent_decode_str(raw).decode_utf8().ok()?
            };
            let lower = decoded.to_lowercase();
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
        })
    }

    fn resolve(&self, source: &str, key: &str, wiki: bool) -> Target {
        let relative = key.starts_with("./") || key.starts_with("../");
        let rooted = key.starts_with('/');
        let folder = source.rsplit_once('/').map_or("", |(parent, _)| parent);
        let local = || {
            let parent = folder.to_lowercase();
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
            return if rooted || wiki {
                exact
            } else {
                exact.or_else(local)
            }
            .unwrap_or(Target::Missing);
        }
        if !wiki && let Some(hit) = local() {
            return hit;
        }
        self.names.get(key).copied().unwrap_or(Target::Missing)
    }
}
