//! Read only the note attributes used by color groups and link counts. The Markdown
//! parser already separates visible text from link destinations and code.
use pulldown_cmark::{Event, Tag, TagEnd};
use serde_json::Value;
use std::{collections::BTreeMap, ops::Range};

#[derive(Debug, Default, PartialEq, Eq)]
pub struct NoteMetadata {
    pub(crate) tags: Vec<String>,
    pub(crate) properties: BTreeMap<String, Property>,
    /// Counts for the source note. Never store the text of a missing link.
    pub unresolved: usize,
    pub ambiguous: usize,
}

#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Property {
    pub values: Vec<String>,
    pub is_null: bool,
}

#[derive(Default)]
pub(crate) struct Reader {
    note: NoteMetadata,
    excluded: usize,
    comment: bool,
}

impl Reader {
    /// Track Obsidian comments across Markdown events, including links and
    /// paragraph breaks. A links-only scan skips tags, and YAML without links.
    pub fn observe(
        &mut self,
        event: &Event<'_>,
        text: &str,
        range: Range<usize>,
        indexed: bool,
    ) -> bool {
        match event {
            Event::Start(Tag::MetadataBlock(_)) => {
                let block = &text[range.clone()];
                if range.start == 0 && (indexed || block.contains("[[")) {
                    self.frontmatter(block);
                }
                self.excluded += 1;
            }
            Event::Start(Tag::CodeBlock(_) | Tag::Image { .. } | Tag::Link { .. }) => {
                self.excluded += 1;
            }
            Event::End(
                TagEnd::CodeBlock | TagEnd::MetadataBlock(_) | TagEnd::Image | TagEnd::Link,
            ) => {
                self.excluded -= 1;
            }
            Event::Text(_) if self.excluded == 0 => {
                // Use the source offsets so an escaped hash is still escaped.
                let mut offset = range.start;
                for (i, part) in text[range].split("%%").enumerate() {
                    if i > 0 {
                        // Markdown may put an escaping backslash in the
                        // preceding event. Check the original source.
                        let escapes = text[..offset]
                            .bytes()
                            .rev()
                            .take_while(|&c| c == b'\\')
                            .count();
                        if escapes.is_multiple_of(2) {
                            self.comment = !self.comment;
                        }
                        offset += 2;
                    }
                    if indexed && !self.comment {
                        for (pos, _) in part.match_indices('#') {
                            let begin = offset + pos;
                            if text[..begin].ends_with(|c: char| {
                                !c.is_whitespace() && !"([{'\"“‘>*~".contains(c)
                            }) {
                                continue;
                            }
                            let tag = text[begin + 1..].split(|c| !tag_char(c)).next().unwrap();
                            self.add_tag(tag);
                        }
                    }
                    offset += part.len();
                }
            }
            _ => {}
        }
        self.comment
    }

    fn frontmatter(&mut self, block: &str) {
        let Some((_, body)) = block.split_once('\n') else {
            return;
        };
        let Some((yaml, _)) = body.trim_end().rsplit_once('\n') else {
            return;
        };
        // Malformed metadata must never take the rest of the note or its links
        // out of the graph. The YAML reader has no filesystem include support.
        let Ok(Value::Object(fields)) = serde_saphyr::from_str(yaml) else {
            return;
        };
        for (name, value) in fields {
            let name = name.trim().to_lowercase();
            let list = value
                .as_array()
                .map_or(std::slice::from_ref(&value), Vec::as_slice);
            let values: Vec<_> = list
                .iter()
                .filter_map(|v| match v {
                    Value::String(s) => Some(s.trim().to_lowercase()),
                    Value::Number(_) | Value::Bool(_) => Some(v.to_string()),
                    _ => None,
                })
                .collect();
            if matches!(name.as_str(), "tags" | "tag") {
                for tag in values.iter().flat_map(|s| s.split([',', ' '])) {
                    self.add_tag(tag.trim().trim_start_matches('#'));
                }
            }
            self.note.properties.insert(
                name,
                Property {
                    values,
                    is_null: value.is_null(),
                },
            );
        }
    }

    fn add_tag(&mut self, tag: &str) {
        if valid_tag(tag) {
            self.note.tags.push(tag.to_lowercase());
        }
    }

    /// Obsidian links a text or list property whose entire value is a wikilink.
    pub fn property_links(&self) -> impl Iterator<Item = &str> {
        self.note
            .properties
            .values()
            .flat_map(|property| &property.values)
            .filter_map(|value| {
                let link = value.strip_prefix("[[")?.strip_suffix("]]")?;
                (!link.contains(['[', ']'])).then(|| link.split('|').next().unwrap())
            })
    }

    pub fn finish(self) -> NoteMetadata {
        self.note
    }
}

fn tag_char(c: char) -> bool {
    c.is_alphanumeric()
        || matches!(c, '_' | '-' | '/' | '\u{0300}'..='\u{036f}' | '\u{1f000}'..='\u{1faff}' | '\u{fe0f}' | '\u{200d}')
}

pub(crate) fn valid_tag(tag: &str) -> bool {
    tag.chars().all(tag_char) && tag.chars().any(|c| !c.is_numeric() && c != '/')
}
