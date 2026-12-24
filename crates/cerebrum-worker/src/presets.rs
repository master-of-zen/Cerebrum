//! A short-lived helper for the editor. No vault is opened by this command.
use cerebrum_core::preset::Preset;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    env, fs,
    io::{self, Read, Write},
    path::{Path, PathBuf},
};
use tempfile::NamedTempFile;

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Library {
    version: u8,
    personal: Vec<Value>,
}

/// Entries this version cannot use stay in the file exactly as they were.
#[derive(Default)]
struct Styles {
    usable: Vec<Preset>,
    skipped: Vec<Value>,
}

impl Styles {
    fn notice(&self) -> Option<String> {
        let first = self.skipped.first()?;
        // The file can be edited by hand, so don't trust the name's length.
        let name: String = first["name"]
            .as_str()
            .unwrap_or_default()
            .chars()
            .filter(|c| !c.is_control())
            .take(48)
            .collect();
        Some(match (self.skipped.len(), name.is_empty()) {
            (1, false) => {
                format!(
                    "Skipped “{name}”. This version can’t read it. It is still in presets.json."
                )
            }
            (n, _) => format!(
                "Skipped {n} saved {} this version can’t read. {} still in presets.json.",
                if n == 1 { "preset" } else { "presets" },
                if n == 1 { "It is" } else { "They are" }
            ),
        })
    }

    fn reserves(&self, preset: &Preset) -> bool {
        self.skipped.iter().any(|entry| {
            entry["spatial"].as_bool() == Some(preset.spatial)
                && entry["name"]
                    .as_str()
                    .is_some_and(|name| preset.matches(name, preset.spatial))
        })
    }
}

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "lowercase", deny_unknown_fields)]
enum Command {
    List,
    Save {
        preset: Preset,
        replace: bool,
        expected: Option<Box<Preset>>,
    },
    Delete {
        name: String,
        spatial: bool,
        expected: Option<Preset>,
    },
}

fn config() -> Result<PathBuf, String> {
    env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))
        .map(|p| p.join("cerebrum"))
        .ok_or_else(|| "No configuration directory found.".into())
}

fn restore_bloom(preset: &mut Preset) {
    preset
        .bloom
        .get_or_insert(if preset.spatial { 100 } else { 0 });
}

fn read_library(path: &Path, builtins: &[Preset]) -> Result<Styles, String> {
    let bytes = match fs::read(path) {
        Ok(data) => data,
        Err(e) if e.kind() == io::ErrorKind::NotFound => {
            return Ok(Styles::default());
        }
        Err(e) => return Err(e.to_string()),
    };
    let library: Library = serde_json::from_slice(&bytes)
        .map_err(|_| "Cannot parse presets.json. Your file was left intact.")?;
    if library.version != 1 {
        return Err("Unsupported preset library version.".into());
    }
    let mut names = HashSet::new();
    let mut styles = Styles::default();
    for raw in library.personal {
        // One damaged entry, or one from a newer version, must not take the
        // other presets with it.
        let Some(entry) = Preset::deserialize(&raw)
            .ok()
            .map(|mut entry| {
                restore_bloom(&mut entry);
                entry
            })
            .filter(|entry| entry.validate().is_ok())
        else {
            styles.skipped.push(raw);
            continue;
        };
        if !names.insert((entry.spatial, entry.name.to_lowercase())) {
            return Err("Duplicate names in presets.json. Your file was left intact.".into());
        }
        styles.usable.push(entry);
    }
    // "Obsidian" was available for personal styles before it was bundled.
    // Disambiguate in memory. Listing a library must never rewrite the file.
    if let Some(entry) = styles
        .usable
        .iter_mut()
        .find(|p| p.matches("Obsidian", false))
    {
        let mut name = format!("{} (personal)", entry.name);
        let mut suffix = 2;
        while names.contains(&(false, name.to_lowercase())) {
            name = format!("{} (personal {suffix})", entry.name);
            suffix += 1;
        }
        names.remove(&(false, entry.name.to_lowercase()));
        entry.name = name;
    }
    for entry in builtins {
        if names.contains(&(entry.spatial, entry.name.to_lowercase())) {
            return Err("Duplicate names in presets.json. Your file was left intact.".into());
        }
    }
    Ok(styles)
}

fn execute(dir: &Path, command: Command) -> Result<Value, String> {
    let mut builtins: Vec<Preset> =
        serde_json::from_str(include_str!("looks.json")).map_err(|e| e.to_string())?;
    builtins.iter_mut().for_each(restore_bloom);
    let file = dir.join("presets.json");
    let writing = !matches!(command, Command::List);
    // Lock a separate file since the library itself is replaced by rename.
    let _guard = if writing {
        fs::create_dir_all(dir).map_err(|e| e.to_string())?;
        let lock = fs::OpenOptions::new()
            .create(true)
            .truncate(false)
            .write(true)
            .open(dir.join("library.lock"))
            .map_err(|e| e.to_string())?;
        lock.try_lock()
            .map_err(|_| "The library is busy. Please try again.")?;
        Some(lock)
    } else {
        None
    };
    let mut library = match read_library(&file, &builtins) {
        Ok(library) => library,
        // The bundled styles remain available while a damaged library is repaired.
        Err(warning) if !writing => {
            return Ok(json!({"builtins":builtins,"personal":[],"warning":warning}));
        }
        Err(error) => return Err(error),
    };
    // The file lock serializes writes, but a second editor may have changed
    // this specific preset since the first editor showed its confirmation.
    // Older clients don't send a snapshot. Keep their commands readable.
    const REMOVED: &str = "This preset no longer exists. Refresh presets before trying again.";
    let reserved = matches!(&command, Command::Save { preset, .. } if library.reserves(preset));
    let items = &mut library.usable;
    let check = |current: &Preset, expected: Option<&mut Preset>| {
        if expected.is_some_and(|value| {
            restore_bloom(value);
            value != current
        }) {
            return Err(
                "This preset changed in another window. Refresh presets before trying again.",
            );
        }
        Ok(())
    };
    match command {
        Command::List => {}
        Command::Save {
            mut preset,
            replace,
            mut expected,
        } => {
            restore_bloom(&mut preset);
            preset.validate()?;
            if builtins
                .iter()
                .any(|p| p.matches(&preset.name, preset.spatial))
            {
                return Err("Choose a new name to customize a built-in style.".into());
            }
            if reserved {
                return Err(
                    "A preset this version can’t read uses that name. Choose another.".into(),
                );
            }
            let slot = items
                .iter()
                .position(|p| p.matches(&preset.name, preset.spatial));
            match (slot, replace) {
                (Some(i), true) => {
                    check(&items[i], expected.as_deref_mut())?;
                    items[i] = preset;
                }
                (None, false) => items.push(preset),
                (None, true) => return Err(REMOVED.into()),
                (Some(_), false) => return Err("That name is already in use.".into()),
            }
        }
        Command::Delete {
            name,
            spatial,
            mut expected,
        } => {
            let i = items
                .iter()
                .position(|p| p.matches(&name, spatial))
                .ok_or(REMOVED)?;
            check(&items[i], expected.as_mut())?;
            items.remove(i);
        }
    }
    if writing {
        let mut temp = NamedTempFile::new_in(dir).map_err(|e| e.to_string())?;
        let mut personal = Vec::new();
        for entry in &library.usable {
            personal.push(serde_json::to_value(entry).map_err(|e| e.to_string())?);
        }
        personal.extend(library.skipped.iter().cloned());
        let contents = Library {
            version: 1,
            personal,
        };
        serde_json::to_writer_pretty(&mut temp, &contents).map_err(|e| e.to_string())?;
        temp.flush()
            .and_then(|_| temp.as_file().sync_all())
            .map_err(|e| e.to_string())?;
        temp.persist(&file).map_err(|e| e.to_string())?;
    }
    let mut result = json!({"builtins":builtins,"personal":library.usable});
    if let Some(notice) = library.notice() {
        result["notice"] = notice.into();
    }
    Ok(result)
}

pub fn run() -> Result<(), String> {
    // An update can contain two complete styles including 32 Unicode queries each.
    let request = serde_json::from_reader(io::stdin().lock().take(131072))
        .map_err(|_| "Invalid preset request.")?;
    let result = execute(&config()?, request)?;
    serde_json::to_writer(io::stdout().lock(), &result).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn example() -> Preset {
        let mut styles: Vec<Preset> = serde_json::from_str(include_str!("looks.json")).unwrap();
        for style in &styles {
            style.validate().unwrap();
        }
        let mut p = styles.remove(0);
        p.name = "My daylight".into();
        p
    }

    #[test]
    fn old_styles_start_plain_and_color_rules_survive_a_round_trip() {
        let mut raw = json!(example());
        raw["bloom"] = json!(60);
        raw.as_object_mut().unwrap().remove("coloring");
        let old: Preset = serde_json::from_value(raw.clone()).unwrap();
        assert_eq!(old.coloring, Default::default());
        raw["coloring"] = json!({
            "mode": "groups", "by": "property", "property": "status", "palette": "ink",
            "groups": [
                {"query": "path:Sky/", "color": "#ABCDEF", "enabled": true},
                {"query": "tag:#space [priority:>=3]", "color": "#000000", "enabled": false}
            ]
        });
        let dir = tempfile::tempdir().unwrap();
        let preset = serde_json::from_value(raw.clone()).unwrap();
        execute(
            dir.path(),
            Command::Save {
                preset,
                replace: false,
                expected: None,
            },
        )
        .unwrap();
        let listed = execute(dir.path(), Command::List).unwrap();
        assert_eq!(listed["personal"][0], raw);
        raw["coloring"]["groups"][0]["query"] = json!("tag:");
        let preset = serde_json::from_value(raw.clone()).unwrap();
        assert!(
            execute(
                dir.path(),
                Command::Save {
                    preset,
                    replace: true,
                    expected: None,
                }
            )
            .is_err()
        );
        assert_eq!(execute(dir.path(), Command::List).unwrap(), listed);
        raw["coloring"]["vault"] = json!("/unrelated");
        assert!(serde_json::from_value::<Preset>(raw).is_err());
    }

    #[test]
    fn names_are_independent_by_mode_and_builtins_are_protected() {
        let dir = tempfile::tempdir().unwrap();
        let mut p = example();
        let save = |preset: Preset, replace| {
            execute(
                dir.path(),
                Command::Save {
                    preset,
                    replace,
                    expected: None,
                },
            )
        };
        let first = save(p.clone(), false).unwrap();
        assert_eq!(first["builtins"].as_array().unwrap().len(), 7);
        p.name = "MY DAYLIGHT".into();
        assert!(save(p.clone(), false).is_err());
        p.spatial = true;
        p.motion = 1;
        p.labels = 6;
        save(p.clone(), false).unwrap();
        p.fps = 35;
        save(p.clone(), true).unwrap();
        let list = execute(dir.path(), Command::List).unwrap();
        assert_eq!(list["personal"][0]["fps"], 20);
        assert_eq!(list["personal"][1]["fps"], 35);
        let result = execute(
            dir.path(),
            Command::Delete {
                name: "my daylight".into(),
                spatial: true,
                expected: Some(p.clone()),
            },
        )
        .unwrap();
        assert_eq!(result["personal"].as_array().unwrap().len(), 1);
        p.name = "Deep space".into();
        assert!(save(p, true).is_err());
    }

    #[test]
    fn legacy_styles_keep_their_appearance_and_gain_default_forces() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("presets.json");
        let mut raw = json!(example());
        let fields = raw.as_object_mut().unwrap();
        fields.remove("forces");
        fields.remove("minimal");
        fields.remove("bloom");
        fields.remove("skyGlow");
        fields.remove("starDensity");
        raw["name"] = json!("Obsidian");
        raw["background"] = json!("#021e35");
        let mut other = raw.clone();
        other["name"] = json!("Obsidian (personal)");
        let old = json!({"version":1,"personal":[raw,other]}).to_string();
        fs::write(&file, &old).unwrap();
        let result = execute(dir.path(), Command::List).unwrap();
        let first = &result["personal"][0];
        assert_eq!(first["name"], "Obsidian (personal 2)");
        assert_eq!(first["minimal"], false);
        assert_eq!(first["bloom"], 0);
        assert_eq!(first["skyGlow"], 100);
        assert_eq!(first["starDensity"], 100);
        assert_eq!(result["builtins"][4]["bloom"], 100);
        assert_eq!(first["background"], "#021e35");
        assert_eq!(
            first["forces"],
            json!({"center":100,"repel":100,"link":100,"distance":100})
        );
        assert_eq!(fs::read_to_string(&file).unwrap(), old);

        let mut preset: Preset = serde_json::from_value(first.clone()).unwrap();
        preset.forces.center = 125;
        execute(
            dir.path(),
            Command::Save {
                preset,
                replace: true,
                expected: None,
            },
        )
        .unwrap();
        let updated = execute(dir.path(), Command::List).unwrap();
        assert_eq!(updated["personal"][0]["forces"]["center"], 125);
        assert_eq!(updated["personal"][1]["name"], "Obsidian (personal)");
    }

    #[test]
    fn reject_invalid_values_and_unrelated_fields() {
        let mut p = example();
        p.forces.repel = 9;
        assert!(p.validate().is_err());
        p.forces.repel = 301;
        assert!(p.validate().is_err());
        p.forces.repel = 100;
        p.fps = 0;
        assert!(p.validate().is_err());
        p.fps = 60;
        p.bloom = Some(200);
        p.validate().unwrap();
        p.bloom = Some(201);
        assert!(p.validate().is_err());
        p.bloom = Some(0);
        p.sky_glow = 201;
        assert!(p.validate().is_err());
        p.sky_glow = 0;
        p.star_density = 201;
        assert!(p.validate().is_err());
        p.star_density = 0;
        p.validate().unwrap();
        p.node = "#ABCXYZ".into();
        assert!(p.validate().is_err());
        let mut raw = json!(example());
        raw["vault"] = json!("/some/path");
        assert!(serde_json::from_value::<Preset>(raw).is_err());
    }

    #[test]
    fn unreadable_entries_are_skipped_and_kept_in_the_file() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("presets.json");
        let mut newer = json!(example());
        newer["name"] = json!("From the future");
        newer["linkWidth"] = json!(2);
        let mut invalid = json!(example());
        invalid["name"] = json!("Too fast");
        invalid["fps"] = json!(90);
        let write = |personal: Value| {
            fs::write(&file, json!({"version":1,"personal":personal}).to_string()).unwrap();
        };
        write(json!([newer, example()]));
        let listed = execute(dir.path(), Command::List).unwrap();
        assert_eq!(listed["personal"], json!([example_saved()]));
        assert!(listed["warning"].is_null());
        let notice = listed["notice"].as_str().unwrap();
        assert!(notice.contains("From the future"));

        write(json!([newer, example(), invalid, "not a preset"]));
        let listed = execute(dir.path(), Command::List).unwrap();
        assert!(
            listed["notice"]
                .as_str()
                .unwrap()
                .contains("3 saved presets")
        );
        let save = |name: &str| {
            let mut preset = example();
            preset.name = name.into();
            execute(
                dir.path(),
                Command::Save {
                    preset,
                    replace: false,
                    expected: None,
                },
            )
        };
        // Reusing a skipped name would leave duplicates for a newer version.
        assert!(save("FROM the future").is_err());
        let saved = save("Another").unwrap();
        assert_eq!(saved["personal"].as_array().unwrap().len(), 2);
        assert!(saved["notice"].is_string());
        execute(
            dir.path(),
            Command::Delete {
                name: "Another".into(),
                spatial: false,
                expected: None,
            },
        )
        .unwrap();
        let stored: Value = serde_json::from_slice(&fs::read(&file).unwrap()).unwrap();
        assert_eq!(
            stored["personal"],
            json!([example_saved(), newer, invalid, "not a preset"])
        );
    }

    fn example_saved() -> Preset {
        let mut preset = example();
        restore_bloom(&mut preset);
        preset
    }

    #[test]
    fn corrupt_libraries_are_never_overwritten() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("presets.json");
        fs::write(&path, b"{broken").unwrap();
        let result = execute(dir.path(), Command::List).unwrap();
        assert!(result["warning"].is_string());
        assert_eq!(result["builtins"].as_array().unwrap().len(), 7);
        assert!(
            execute(
                dir.path(),
                Command::Save {
                    preset: example(),
                    replace: false,
                    expected: None,
                }
            )
            .is_err()
        );
        assert_eq!(fs::read(path).unwrap(), b"{broken");
    }

    #[test]
    fn ambiguous_names_in_a_manually_edited_library_are_rejected() {
        let dir = tempfile::tempdir().unwrap();
        let mut other = example();
        other.name = other.name.to_uppercase();
        let library = json!({"version":1,"personal":[example(),other]});
        let file = dir.path().join("presets.json");
        fs::write(&file, library.to_string()).unwrap();
        let result = execute(dir.path(), Command::List).unwrap();
        assert!(result["warning"].as_str().unwrap().contains("Duplicate"));
        assert!(result["personal"].as_array().unwrap().is_empty());
        assert!(
            execute(
                dir.path(),
                Command::Delete {
                    name: other.name,
                    spatial: false,
                    expected: None,
                }
            )
            .is_err()
        );
        assert_eq!(fs::read_to_string(file).unwrap(), library.to_string());
    }
}
