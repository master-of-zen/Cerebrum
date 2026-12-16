import QtQuick
import "io.github.master_of_zen.cerebrum/contents/ui"
import "io.github.master_of_zen.cerebrum/contents/ui/Styles.js" as Styles

// Each display has an independent in-memory draft. Only apply() writes to Plasma.
QtObject {
    id: session
    required property var desktop
    property bool useStartupVault: false
    property string startupVault: ""
    readonly property StyleLibrary library: StyleLibrary { objectName: "library" }
    property string vault: ""
    property bool hover: false
    property bool pulseLinks: true
    property var displays: []
    property var drafts: []
    property var original: []
    property var offlineOriginal: null
    property int index: -1
    property bool started: false
    property bool applying: false
    property bool applyAll: false
    property bool stale: false
    property bool keepingEdits: false
    property bool outputsChangedDuringRequest: false
    property string problem: ""
    readonly property var display: displays[index] ?? null
    readonly property bool ready: !!display && desktop.installed && !desktop.busy && !stale
    readonly property var draft: ({
        vault: vault, flat: library.flat, space: library.space,
        spatial: library.spatial, hover: hover, pulseLinks: pulseLinks
    })
    readonly property bool edited: display ? changedAt(index)
                                           : !!offlineOriginal && !Styles.equal(offlineOriginal, draft)
    readonly property bool current: !!display?.config && !edited && !stale
    onDraftChanged: if (ready && !applying) problem = ""
    signal applied(int amount)
    signal switched()

    function fromDesktop(config) {
        if (!config) {
            return {vault:"", spatial:false, hover:false, pulseLinks:true,
                flat:Styles.defaults(false), space:Styles.defaults(true)}
        }
        return {
            vault: desktop.absolutePath(config.Vault), spatial:config.Spatial, hover:config.Hover,
            pulseLinks:config.PulseLinks, flat:Styles.desktop(config,false), space:Styles.desktop(config,true)
        }
    }
    function load(values) {
        vault = values.vault
        hover = values.hover
        pulseLinks = values.pulseLinks
        library.flat = values.flat
        library.space = values.space
        library.spatial = values.spatial
        switched()
    }
    function select(next) {
        if (next === index || !displays[next] || desktop.busy) return
        if (index >= 0) drafts[index] = draft
        index = next
        load(drafts[next])
    }
    function changedAt(i) {
        return !!original[i] && !Styles.equal(original[i], i === index ? draft : drafts[i])
    }
    function hasEdits() {
        return edited || original.some((value, i) => changedAt(i))
    }
    function reset() {
        const saved = original[index] ?? offlineOriginal
        if (saved) load(saved)
    }
    function refresh(keep = false) {
        if (desktop.busy) return
        problem = ""
        applying = false
        keepingEdits = keep
        desktop.refresh()
    }
    function apply(all) {
        if (!ready || (all && displays.length < 2)) return
        applying = true
        problem = ""
        applyAll = all
        desktop.apply(index, all, draft)
    }
    function label(s) {
        if (!s) return qsTr("Preview only")
        return qsTr("Display %1").arg(s.screen + 1) + (s.connector ? "  ·  " + s.connector : "")
    }
    function recordApplied(screens, amount) {
        // Apply to all writes in screen order and stops on the first failure.
        // Only advance the baseline for writes Plasma has already verified.
        const originals = original.slice()
        const updated = displays.slice()
        for (let n = 0; n < amount; ++n) {
            const i = applyAll ? n : index
            updated[i] = screens[i]
            originals[i] = fromDesktop(screens[i].config)
            drafts[i] = originals[i]
        }
        original = originals
        displays = updated
        if (!applyAll || index < amount) {
            // Use Plasma's normalized color groups for the selected display.
            library.flat = original[index].flat
            library.space = original[index].space
        }
    }
    function loaded(screens, error, amount) {
        const wasApplying = applying
        const keep = keepingEdits
        keepingEdits = false
        applying = false
        if (wasApplying && amount) recordApplied(screens, amount)
        if (outputsChangedDuringRequest) {
            outputsChangedDuringRequest = false
            stale = true
            error = qsTr("Displays changed during the request. Reload to check the connected displays.")
        }
        if (error) {
            if (!started) {
                if (useStartupVault) vault = startupVault
                offlineOriginal = draft
            }
            started = true
            problem = (amount === 1 ? qsTr("Applied to 1 display. ")
                     : amount ? qsTr("Applied to %1 displays. ").arg(amount) : "") + error
            if (!wasApplying || amount || screens.length) stale = true
            return
        }
        problem = ""
        stale = false
        if (wasApplying) {
            applied(amount)
            return
        }
        const preferred = screens.findIndex(s => s.config !== undefined)
        const previous = screens.findIndex(s => s.id === display?.id && s.activity === display?.activity)
        const selected = previous >= 0 ? previous : Math.max(0, preferred)
        const saved = screens.map(s => fromDesktop(s.config))
        const next = saved.slice()
        if (keep && !display) {
            // A preview made before connecting to Plasma has no target yet.
            next[selected] = draft
        } else if (keep) {
            // Validate every edited target before replacing any local state.
            // Screen numbers can change across a disconnect or rearrangement.
            for (let i = 0; i < displays.length; ++i) {
                if (!changedAt(i)) continue
                const old = displays[i]
                const target = screens.findIndex(s => s.id === old.id && s.activity === old.activity
                    && (!s.connector || !old.connector || s.connector === old.connector))
                if (target < 0 || old.plugin !== screens[target].plugin
                        || !Styles.equal(original[i], saved[target])) {
                    stale = true
                    problem = qsTr("%1 changed or disconnected. Your edits are still here. Reconnect the display or save your style before discarding edits.").arg(label(old))
                    return
                }
                next[target] = i === index ? draft : drafts[i]
            }
        }
        displays = screens
        index = selected
        original = saved
        drafts = next
        const settings = drafts[index] ?? fromDesktop(null)
        load(!started && useStartupVault ? Object.assign({}, settings, {vault:startupVault}) : settings)
        started = true
        if (!desktop.installed) problem = qsTr("Install the Cerebrum wallpaper to enable Apply.")
    }
    readonly property Connections events: Connections {
        target: session.desktop
        function onFinished(screens, error, amount) { session.loaded(screens, error, amount) }
        function onOutputsChanged() {
            if (session.desktop.busy) session.outputsChangedDuringRequest = true
            session.stale = true
            session.problem = qsTr("Displays changed. Reload to choose a connected display.")
        }
    }
    Component.onCompleted: refresh()
}
