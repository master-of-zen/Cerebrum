# Using Cerebrum

## Preview your notes

Open a local folder with **Ctrl+O** or drop it on the preview. To try
Cerebrum with no personal notes, select **Use sample vault** from the
folder menu. Opening a folder leaves your current wallpaper in place.

In the default **Obsidian** style, hover over a dot or zoom in to see
titles. For labels at the fitted view, choose **Appearance → Show labels
→ Always**. **Max labels** is an upper limit. The renderer skips
overlapping labels and caps 3D at seven.

| In the desktop app | Action |
| --- | --- |
| **Ctrl+F** | Find a note by title. Use **↑**, **↓** or **Enter** to cycle through matches. **Esc** clears the search. |
| **Ctrl+S** | Save the current 2D or 3D style to the preset library. |
| **F11** / **Esc** | Enter or leave full screen. |
| **F1** | Show controls and shortcuts. |

Click the preview to use these controls.

| In the graph | Action |
| --- | --- |
| Drag the background | Pan in 2D or rotate in 3D. |
| Scroll, **+**, **−**, **R** | Zoom or fit the graph with **R**. |
| **2**, **3**, **M** | Switch views or cycle motion with **M**. |
| **P**, **G** | Open Appearance or Node colors. |
| **O** | Inspect link counts and recent changes in Observatory. |
| **Space**, **L** | Pause the preview or hide names in the preview. |

The eye button, **L** and `cerebrum --no-labels` hide preview titles,
search and category names. The folder path and editor fields remain visible.
To hide titles **on the wallpaper**, set **Max labels** to **0** for the
active style and click **Apply wallpaper**.

## Set up a display

Choose the display before editing. **Apply wallpaper** stores the folder,
both styles, the active view, **Desktop hover** and **Pulse new links**
on that display in the current Plasma activity. The arrow beside Apply
lets you replace every connected display's wallpaper after confirmation.
Camera position, zoom, search and preview pause stay local to the preview.
For a stationary wallpaper, choose **Settle** in 2D or **Still** in 3D.

Each display keeps a separate draft while the app is open. The display
menu marks edited displays. **Revert** restores the selected display.
If you change outputs or edit the wallpaper in Plasma, reload desktop
settings from the display menu. Save any styles you want to keep first.

**Save preset…** saves just the current view's appearance, colors,
forces and motion. Type a name and press **Enter**. Choose the same name
to update a personal preset after confirmation. Presets are shared with
Plasma's wallpaper settings and stored in
`${XDG_CONFIG_HOME:-~/.config}/cerebrum/presets.json`.

## Check the graph

- **No notes.** Cerebrum reads UTF-8 `.md` files in the selected folder
  and its subfolders. It skips hidden entries and symbolic links. Choose
  the original folder if you normally use a symlink.
- **Missing connections.** Open **Observatory**. **Notes to check** lists
  the source notes when titles are visible. Unresolved references
  have no matching note. Ambiguous ones match several notes. Include a
  folder in a wikilink, for example `[[Sky/Orion]]`, or use a relative
  Markdown link such as `[chart](../Star%20Chart.md)`. Repeated links count
  once per direction. Self-links and links in code or comments are ignored.
- **Last good graph.** A read failed. Check the drive, file permissions
  and UTF-8 encoding. The preview can recover as files change. Click
  **Retry** to check again without clearing the graph. If the folder
  moved, choose it again. **Reload vault** starts a new preview.
- **Preview only.** Applying requires a running KDE Plasma 6 session and
  the installed Cerebrum wallpaper. After installing, reload desktop settings.
  If the installer reports a changed renderer, sign out and back in.

The standalone `./kde/preview.sh` window has a smaller set of controls.
Move the pointer to the bottom or press **H** to show them. Use **P**
for presets, **G** for node colors, **O** for Observatory and **Ctrl+R**
to retry a scan. **Esc** closes an open panel, then the preview.

## Remove Cerebrum

First choose another wallpaper on each display in Plasma. For a per-user
installation run `python3 ./Cerebrum-0.4.0-x86_64.pyz --uninstall` or
`./kde/install.sh --uninstall` from the source tree. For the Arch package,
run `sudo pacman -R cerebrum`. Your vault and personal presets stay in place.
