.pragma library

function defaultColoring() {
    return {mode: "off", by: "folder", property: "", palette: "soft", groups: []}
}

// Plasma may contain styles from an older version, or hand-edited JSON.
function coloring(input) {
    const next = defaultColoring()
    if (!input || typeof input !== "object") return next
    if (["off","automatic","groups"].includes(input.mode)) next.mode = input.mode
    if (["folder","community","property","tag","links"].includes(input.by)) next.by = input.by
    if (["soft","vivid","ink"].includes(input.palette)) next.palette = input.palette
    if (typeof input.property === "string") next.property = input.property.slice(0,64)
    if (Array.isArray(input.groups)) {
        for (const row of input.groups.slice(0,32)) {
            if (!row || typeof row.query !== "string" || typeof row.color !== "string"
                    || !/^#[0-9a-fA-F]{6}$/.test(row.color)) continue
            next.groups.push({query:row.query.slice(0,256),color:row.color,enabled:row.enabled !== false})
        }
    }
    return next
}

// JSON object key ordering differs between QML values and QVariantMaps.
function equal(a,b) {
    if (a === b) return true
    if (!a || !b || typeof a !== "object" || typeof b !== "object") return false
    const keys = Object.keys(a)
    return keys.length === Object.keys(b).length && keys.every(k => equal(a[k],b[k]))
}

function defaults(space) {
    return {
        name: space ? "Deep space" : "Obsidian", spatial: space, minimal: !space,
        background: space ? "#050810" : "#23252b", accent: space ? "#89caff" : "#b4a0ff",
        node: space ? "#bed3fa" : "#bec5cd", link: space ? "#89caff" : "#414141",
        size: 100, opacity: space ? 23 : 100, labels: space ? 7 : 100, labelSize: space ? 13 : 16,
        bloom: space ? 100 : 0, skyGlow: 100, starDensity: 100, labelsAtFit: false,
        motion: space ? 0 : 1, fps: 20, speed: 100,
        coloring: defaultColoring(),
        forces: {center: 100, repel: 100, link: 100, distance: 100}
    }
}

// Applied styles live in Plasma's config, independently of the Rust library.
// Check them here so malformed or old settings cannot break frame requests.
function sanitized(values, space) {
    const style = defaults(space)
    style.coloring = coloring(values.coloring)
    style.minimal = !space && values.minimal === true
    style.labelsAtFit = values.labelsAtFit === true
    if (!style.minimal) style.labelSize = 13
    if (values.forces) {
        for (const key of Object.keys(style.forces)) {
            const value = values.forces[key]
            if (Number.isInteger(value) && value >= 10 && value <= 300) style.forces[key] = value
        }
    }
    if (typeof values.name === "string" && values.name.trim() && values.name.length <= 48)
        style.name = values.name.trim()
    for (const k of ["background", "accent", "node", "link"]) {
        if (typeof values[k] === "string" && /^#[a-f0-9]{6}$/i.test(values[k]))
            style[k] = values[k]
    }
    const bounds = {
        size: [50, 250], bloom: [0, 200], skyGlow: [0, 200], starDensity: [0, 200],
        opacity: [0, 100], labels: [0, space ? 7 : 100],
        labelSize: [10, 24], motion: [0, 2], fps: [1, 60], speed: [10, 300]
    }
    for (const k of Object.keys(bounds)) {
        if (Number.isInteger(values[k]))
            style[k] = Math.max(bounds[k][0], Math.min(bounds[k][1], values[k]))
    }
    return style
}

// Fall back to the original Plasma keys for installations predating presets.
function desktop(config, space) {
    const raw = space ? config.SpaceStyle : config.FlatStyle
    if (raw) {
        try {
            const parsed = JSON.parse(raw)
            if (parsed && parsed.spatial === space) return sanitized(parsed, space)
        } catch (e) { console.warn("Cerebrum could not read the saved style") }
    }
    // The legacy keys still carry the old factory values on a fresh install.
    // Preserve explicit customizations and migrate unmodified defaults.
    if (!space && String(config.Background) === "#181b21" && String(config.Accent) === "#89caff"
            && config.NodeSize === 100 && config.LinkOpacity === 23
            && config.Labels === 14 && config.Fps === 20 && config.Drift)
        return defaults(false)
    return sanitized({
        name: space ? "Deep space" : "Graphite",
        node: space ? "#bed3fa" : "#a6b4c8", link: space ? "#89caff" : "#93a5be",
        background: space ? undefined : String(config.Background),
        accent: String(config.Accent), size: config.NodeSize, opacity: config.LinkOpacity,
        labels: config.Labels, motion: space ? config.Motion : (config.Drift ? 0 : 2),
        fps: config.Fps
    }, space)
}
