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
    function refresh() {
        if (desktop.busy) return
        problem = ""
        applying = false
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
    function loaded(screens, error, amount) {
        const wasApplying = applying
        applying = false
        if (error) {
            if (!started) {
                if (useStartupVault) vault = startupVault
                offlineOriginal = draft
            }
            started = true
            problem = (amount ? qsTr("Applied to %1 displays. ").arg(amount) : "") + error
            if (!wasApplying || amount || screens.length) stale = true
            return
        }
        problem = ""
        stale = false
        if (wasApplying) {
            const originals = original.slice()
            const updated = displays.slice()
            for (let i = 0; i < screens.length; ++i) {
                if (!applyAll && i !== index) continue
                updated[i] = screens[i]
                originals[i] = fromDesktop(screens[i].config)
                drafts[i] = originals[i]
            }
            original = originals
            displays = updated
            // Use the values confirmed by Plasma, including normalized color groups.
            library.flat = original[index].flat
            library.space = original[index].space
            applied(amount)
            return
        }
        const oldId = display?.id
        displays = screens
        const preferred = displays.findIndex(s => s.config !== undefined)
        const previous = displays.findIndex(s => s.id === oldId)
        index = previous >= 0 ? previous : Math.max(0, preferred)
        original = displays.map(s => fromDesktop(s.config))
        drafts = original.slice()
        const settings = original[index] ?? fromDesktop(null)
        load(!started && useStartupVault ? Object.assign({}, settings, {vault:startupVault}) : settings)
        started = true
        if (!desktop.installed) problem = qsTr("Install the Cerebrum wallpaper to enable Apply.")
    }
    readonly property Connections events: Connections {
        target: session.desktop
        function onFinished(screens, error, amount) { session.loaded(screens, error, amount) }
        function onOutputsChanged() {
            session.stale = true
            session.problem = qsTr("Displays changed. Reload to choose a connected display.")
        }
    }
    Component.onCompleted: refresh()
}
