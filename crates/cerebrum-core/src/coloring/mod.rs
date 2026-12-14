//! Portable note coloring. Only explicit settings are serialized in a preset.
//! A paint result is aligned with the current graph and independent of layout.
mod community;
mod query;

use crate::{Graph, NoteMetadata};
use query::{Note, Query};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Mode {
    #[default]
    Off,
    Automatic,
    Groups,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum By {
    #[default]
    Folder,
    Tag,
    Property,
    Community,
    Links,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Palette {
    #[default]
    Soft,
    Vivid,
    Ink,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Group {
    pub query: String,
    pub color: String,
    #[serde(default = "enabled")]
    pub enabled: bool,
}

fn enabled() -> bool {
    true
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Coloring {
    pub mode: Mode,
    pub by: By,
    pub property: String,
    pub palette: Palette,
    pub groups: Vec<Group>,
}

#[derive(Debug, Default, PartialEq, Eq, Serialize)]
pub struct Paint {
    /// RGB integers. None means the preset's default node color.
    pub colors: Vec<Option<u32>>,
    pub stats: Stats,
}

#[derive(Debug, Default, PartialEq, Eq, Serialize)]
pub struct Stats {
    pub matched: usize,
    pub counts: Vec<usize>,
    pub errors: Vec<Option<&'static str>>,
    pub categories: usize,
    pub legend: Vec<Swatch>,
}

#[derive(Debug, PartialEq, Eq, Serialize)]
pub struct Swatch {
    pub name: String,
    pub color: String,
    pub count: usize,
}

impl Group {
    fn rgb(&self) -> Result<u32, &'static str> {
        self.color
            .strip_prefix('#')
            .filter(|v| v.len() == 6 && v.as_bytes().iter().all(u8::is_ascii_hexdigit))
            .and_then(|v| u32::from_str_radix(v, 16).ok())
            .ok_or("Choose a six-digit hex color.")
    }

    fn compile(&self) -> Result<(Query, u32), &'static str> {
        Ok((Query::parse(&self.query)?, self.rgb()?))
    }
}

impl Coloring {
    pub fn check_limits(&self) -> Result<(), &'static str> {
        if self.groups.len() > 32 {
            return Err("Use up to 32 color groups.");
        }
        if self.property.chars().count() > 64 || self.property.chars().any(char::is_control) {
            return Err("Use up to 64 characters in the property name.");
        }
        for group in &self.groups {
            if group.query.chars().count() > 256 || group.query.chars().any(char::is_control) {
                return Err("Use up to 256 characters in a color query.");
            }
        }
        Ok(())
    }

    pub fn validate(&self) -> Result<(), &'static str> {
        self.check_limits()?;
        for group in &self.groups {
            group.rgb()?;
            if self.mode == Mode::Groups && group.enabled {
                Query::parse(&group.query)?;
            }
        }
        Ok(())
    }

    /// Include category names only for an open editor with labels enabled.
    pub fn paint(
        &self,
        graph: &Graph,
        metadata: &[NoteMetadata],
        degrees: &[usize],
        names: bool,
    ) -> Paint {
        if self.check_limits().is_err() || self.mode == Mode::Off {
            return Paint::default();
        }
        let mut paint = Paint {
            colors: vec![None; graph.notes.len()],
            ..Default::default()
        };
        match self.mode {
            Mode::Off => unreachable!(),
            Mode::Groups => {
                let groups: Vec<_> = self.groups.iter().map(Group::compile).collect();
                paint.stats.errors = groups.iter().map(|g| g.as_ref().err().copied()).collect();
                paint.stats.counts.resize(groups.len(), 0);
                let empty = NoteMetadata::default();
                for (i, path) in graph.notes.iter().enumerate() {
                    let path = path.to_lowercase();
                    let note = Note {
                        path: &path,
                        meta: metadata.get(i).unwrap_or(&empty),
                        links: degrees.get(i).copied().unwrap_or(0),
                    };
                    for (j, group) in groups.iter().enumerate() {
                        if self.groups[j].enabled
                            && let Ok((query, color)) = group
                            && query.matches(&note)
                        {
                            paint.colors[i] = Some(*color);
                            paint.stats.counts[j] += 1;
                            paint.stats.matched += 1;
                            break;
                        }
                    }
                }
            }
            Mode::Automatic => self.automatic(graph, metadata, degrees, names, &mut paint),
        }
        paint
    }

    fn automatic(
        &self,
        graph: &Graph,
        metadata: &[NoteMetadata],
        degrees: &[usize],
        names: bool,
        paint: &mut Paint,
    ) {
        let key = self.property.trim().to_lowercase();
        let hubs = (self.by == By::Community).then(|| community::communities(graph));
        // Borrow the key from the index, so only distinct categories need work.
        let mut categories = HashMap::<&str, (u32, usize)>::new();
        for (i, path) in graph.notes.iter().enumerate() {
            let links = degrees.get(i).copied().unwrap_or(0);
            let category = match self.by {
                By::Folder => path.split_once('/').map(|(folder, _)| folder),
                By::Tag => metadata
                    .get(i)
                    .and_then(|m| m.tags.first())
                    .map(String::as_str),
                By::Property => metadata
                    .get(i)
                    .and_then(|m| m.properties.get(&key))
                    .and_then(|p| p.values.iter().find(|s| !s.is_empty()))
                    .map(String::as_str),
                By::Community => hubs.as_ref().unwrap()[i].map(|hub| graph.notes[hub].as_str()),
                By::Links => Some(link_band(links).0),
            };
            if let Some(category) = category {
                let (color, count) = categories.entry(category).or_insert_with(|| {
                    let shade = if self.by == By::Links {
                        self.palette.shade(link_band(links).1 / 60., 0.5, 0.75)
                    } else {
                        self.palette.color(category)
                    };
                    (shade, 0)
                });
                *count += 1;
                paint.colors[i] = Some(*color);
                paint.stats.matched += 1;
            }
        }
        paint.stats.categories = categories.len();
        if names {
            let mut rows: Vec<_> = categories.into_iter().collect();
            rows.sort_unstable_by(|(a, (_, x)), (b, (_, y))| y.cmp(x).then(a.cmp(b)));
            // Limit the legend even with thousands of distinct property values.
            for (name, (color, count)) in rows.into_iter().take(120) {
                let label = match self.by {
                    By::Community => {
                        let file = name.rsplit('/').next().unwrap();
                        file.rsplit_once('.')
                            .map_or(file, |(stem, _)| stem)
                            .to_owned()
                    }
                    By::Tag => format!("#{name}"),
                    _ => name.to_owned(),
                };
                let name = label.chars().filter(|c| !c.is_control()).take(72).collect();
                paint.stats.legend.push(Swatch {
                    name,
                    color: format!("#{color:06x}"),
                    count,
                });
            }
        }
    }
}

// Fixed cool-to-warm hues make the order independent of the current graph.
fn link_band(links: usize) -> (&'static str, f32) {
    match links {
        0 => ("Isolated", 247.),
        1 => ("1 link", 207.),
        2..=5 => ("2–5 links", 165.),
        6..=15 => ("6–15 links", 55.),
        _ => ("16+ links", 12.),
    }
}

impl Palette {
    // FNV-1a with a final mix. Independent bits control hue, saturation and
    // brightness so similarly hued folders can still be told apart. No other
    // categories or positions enter the calculation.
    fn color(self, name: &str) -> u32 {
        let mut hash = name.bytes().fold(2166136261u32, |h, byte| {
            (h ^ u32::from(byte)).wrapping_mul(16777619)
        });
        hash ^= hash >> 16;
        hash = hash.wrapping_mul(0x21f0aaad);
        hash ^= hash >> 15;
        hash = hash.wrapping_mul(0x735a2d97);
        hash ^= hash >> 15;
        self.shade(
            (hash & 0xffff) as f32 * (6. / 65536.),
            ((hash >> 16) & 255) as f32 / 255.,
            (hash >> 24) as f32 / 255.,
        )
    }

    fn shade(self, hue: f32, tone: f32, value: f32) -> u32 {
        let (low, high) = match self {
            Self::Soft => (105. + 51. * tone, 222. + 33. * value),
            Self::Vivid => (36. + 46. * tone, 234. + 21. * value),
            Self::Ink => (17. + 31. * tone, 109. + 57. * value),
        };
        let channel = |offset: f32| {
            let level = (((hue + offset) % 6. - 3.).abs() - 1.).clamp(0., 1.);
            (low + (high - low) * level).round() as u32
        };
        channel(0.) << 16 | channel(4.) << 8 | channel(2.)
    }
}
