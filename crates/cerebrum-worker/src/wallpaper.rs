//! Validate a draft off the UI thread, immediately before the host applies it.
//! The only output is the six values understood by the Plasma wallpaper.
use cerebrum_core::{load_vault, preset::Preset};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    env,
    io::{self, Read},
    path::Path,
};

#[derive(Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
struct Draft {
    vault: String,
    flat: Preset,
    space: Preset,
    spatial: bool,
    hover: bool,
    pulse_links: bool,
}

fn style(mut preset: Preset, spatial: bool) -> Result<String, String> {
    if preset.spatial != spatial {
        return Err("The wallpaper styles are for the wrong view.".into());
    }
    // Match the preset editor's treatment of a blank New group row.
    preset
        .coloring
        .groups
        .retain(|g| !g.query.trim().is_empty());
    preset.validate().map_err(|e| {
        let view = if spatial { "3D" } else { "2D" };
        format!("Check the {view} style. {e}")
    })?;
    serde_json::to_string(&preset).map_err(|e| e.to_string())
}

fn prepare(draft: Draft, sample: &Path) -> Result<Value, String> {
    let flat = style(draft.flat, false)?;
    let space = style(draft.space, true)?;
    let vault = if draft.vault.is_empty() {
        sample
    } else {
        let path = Path::new(&draft.vault);
        if !path.is_absolute() {
            return Err("Choose an absolute vault path.".into());
        }
        path
    };
    // A previous good frame can still be on screen after a failed rescan.
    let graph = load_vault(vault)
        .map_err(|_| "Cannot read the vault. Check the folder and its Markdown files.")?;
    if graph.notes.is_empty() {
        return Err("Choose a folder containing Markdown notes.".into());
    }
    Ok(json!({
        "Vault": draft.vault,
        "Spatial": draft.spatial,
        "FlatStyle": flat,
        "SpaceStyle": space,
        "Hover": draft.hover,
        "PulseLinks": draft.pulse_links,
    }))
}

pub fn run() -> Result<(), String> {
    let draft = serde_json::from_reader(io::stdin().lock().take(131072))
        .map_err(|_| "Invalid wallpaper settings.")?;
    let sample = env::current_exe()
        .map_err(|e| e.to_string())?
        .parent()
        .map(|p| p.join("sample"))
        .unwrap_or_default();
    let settings = prepare(draft, &sample)?;
    serde_json::to_writer(io::stdout().lock(), &settings).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{fs, path::PathBuf};

    fn draft(vault: PathBuf) -> Draft {
        let styles: Vec<Preset> = serde_json::from_str(include_str!("looks.json")).unwrap();
        Draft {
            vault: vault.to_string_lossy().into_owned(),
            flat: styles[0].clone(),
            space: styles[4].clone(),
            spatial: true,
            hover: false,
            pulse_links: true,
        }
    }

    #[test]
    fn encodes_only_desktop_settings_and_preserves_both_views() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("research ' % & \" λ");
        fs::create_dir(&path).unwrap();
        fs::write(path.join("Private note.md"), "secret text").unwrap();
        let draft = draft(path.clone());
        let result = prepare(draft, dir.path()).unwrap();
        assert_eq!(result.as_object().unwrap().len(), 6);
        assert_eq!(result["Vault"], path.to_str().unwrap());
        assert_eq!(result["Spatial"], true);
        assert_eq!(result["Hover"], false);
        assert_eq!(result["PulseLinks"], true);
        for (field, spatial) in [("FlatStyle", false), ("SpaceStyle", true)] {
            let p: Preset = serde_json::from_str(result[field].as_str().unwrap()).unwrap();
            assert_eq!(p.spatial, spatial);
        }
        assert!(!result.to_string().contains("Private note"));
        assert!(!result.to_string().contains("secret text"));
        assert_eq!(fs::read_dir(path).unwrap().count(), 1);
    }

    #[test]
    fn rejects_stale_vaults_and_invalid_inactive_styles() {
        let dir = tempfile::tempdir().unwrap();
        let sample = || draft(PathBuf::new());
        assert!(prepare(sample(), dir.path()).is_err());
        assert!(prepare(draft("relative".into()), dir.path()).is_err());
        fs::write(dir.path().join("A.md"), [0xff]).unwrap();
        assert!(prepare(sample(), dir.path()).is_err());
        fs::write(dir.path().join("A.md"), "").unwrap();
        assert_eq!(prepare(sample(), dir.path()).unwrap()["Vault"], "");
        let mut bad = sample();
        bad.flat.fps = 0;
        assert!(prepare(bad, dir.path()).unwrap_err().contains("2D"));
        let mut bad = sample();
        bad.space.spatial = false;
        assert!(prepare(bad, dir.path()).is_err());
    }
}
