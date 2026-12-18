//! Portable appearance settings. A style cannot grant access to a vault or input.
use crate::{coloring::Coloring, forces::Forces};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct Preset {
    pub name: String,
    pub spatial: bool,
    #[serde(default)]
    pub minimal: bool,
    #[serde(default)]
    pub forces: Forces,
    #[serde(default)]
    pub coloring: Coloring,
    pub background: String,
    pub accent: String,
    pub node: String,
    pub link: String,
    pub size: u16,
    /// Percent of the standard halo. Older presets used plain dots in 2D
    /// and full-strength star glow in 3D.
    pub bloom: Option<u8>,
    /// Intensity of the colored clouds behind the 3D stars, in percent.
    #[serde(default = "full_percent")]
    pub sky_glow: u8,
    /// Percentage of the original 3D background star count.
    #[serde(default = "full_percent")]
    pub star_density: u8,
    pub opacity: u8,
    pub labels: u8,
    /// The minimal 2D style normally reveals titles only on hover or zoom.
    #[serde(default)]
    pub labels_at_fit: bool,
    #[serde(default = "default_label_size")]
    pub label_size: u8,
    /// 2D: slow drift, Galaxy, settle. 3D: slow orbit, glide, still.
    pub motion: u8,
    pub fps: u8,
    pub speed: u16,
}

fn full_percent() -> u8 {
    100
}

fn default_label_size() -> u8 {
    13
}

impl Preset {
    pub fn validate(&self) -> Result<(), &'static str> {
        self.coloring.validate()?;
        if self.name.trim() != self.name
            || self.name.is_empty()
            || self.name.chars().count() > 48
            || self.name.chars().any(char::is_control)
        {
            return Err("Use a name with 1–48 characters.");
        }
        for color in [&self.background, &self.accent, &self.node, &self.link] {
            if color.len() != 7
                || !color.starts_with('#')
                || !color.as_bytes()[1..].iter().all(u8::is_ascii_hexdigit)
            {
                return Err("Use six-digit hex colors.");
            }
        }
        if !self.forces.valid()
            || !(50..=250).contains(&self.size)
            || self.bloom.is_some_and(|value| value > 200)
            || self.sky_glow > 200
            || self.star_density > 200
            || self.opacity > 100
            || self.labels > if self.spatial { 7 } else { 100 }
            || !(10..=24).contains(&self.label_size)
            || !(1..=60).contains(&self.fps)
            || !(10..=300).contains(&self.speed)
            || self.motion > 2
        {
            return Err("A style setting is outside its allowed range.");
        }
        Ok(())
    }

    pub fn matches(&self, name: &str, spatial: bool) -> bool {
        self.spatial == spatial && self.name.to_lowercase() == name.to_lowercase()
    }
}
