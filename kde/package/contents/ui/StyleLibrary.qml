import QtQuick
import "native" as Native
import "Styles.js" as Styles

QtObject {
    id: library
    property bool spatial: false
    property var flat: Styles.defaults(false)
    property var space: Styles.defaults(true)
    readonly property var current: spatial ? space : flat
    property var builtins: []
    property var personal: []
    readonly property var choices: builtins.concat(personal).filter(p => p.spatial === spatial)
    readonly property var saved: personal.filter(p => p.spatial === spatial)
    property string error: ""
    property string warning: ""
    // Some saved presets were skipped. The rest of the library still works.
    property string notice: ""
    property string message: ""
    property var pending: null
    property var savingSource: null
    readonly property bool busy: pending !== null
    signal edited(var style)
    signal loaded()
    function select(style) {
        if (style.spatial) space = style
        else flat = style
        message = ""
        error = ""
        edited(style)
    }
    function change(field,value) {
        let next = Object.assign({},current)
        next[field] = value
        select(next)
    }
    function request(command) {
        if (busy) return
        error = ""
        message = ""
        pending = command
        backend.request(command)
    }
    function refresh() { request({action:"list"}) }
    function personalNamed(name) {
        return saved.find(p => p.name.toLowerCase() === name.trim().toLowerCase())
    }
    function save(name,replace,expected = null) {
        if (busy) return
        if (replace && !expected) expected = personalNamed(name)
        if (replace && !expected) {
            error = qsTr("This preset no longer exists. Refresh presets before trying again.")
            return
        }
        savingSource = current
        const preset = Object.assign({},current,{name:name.trim()})
        // A blank row is a placeholder until a query is entered.
        const groups = current.coloring.groups.filter(row => row.query.trim())
        preset.coloring = Object.assign({},current.coloring,{groups:groups})
        request({action:"save",preset:preset,replace:replace,expected:expected})
    }
    function remove(name,expected = null) {
        if (!expected) expected = personalNamed(name)
        if (!expected) {
            error = qsTr("This preset no longer exists. Refresh presets before trying again.")
            return
        }
        request({action:"delete",name:name,spatial:spatial,expected:expected})
    }
    property Native.PresetIO backend: Native.PresetIO {
        onFinished: (result,problem) => {
            const command = library.pending
            const source = library.savingSource
            library.savingSource = null
            library.pending = null
            library.error = problem
            if (problem) return
            if (!library.builtins.length) library.builtins = result.builtins
            library.personal = result.personal
            library.warning = result.warning || ""
            library.notice = result.notice || ""
            if (command.action === "save") {
                // Finishing a disk write must not undo subsequent edits.
                if ((command.preset.spatial ? library.space : library.flat) === source)
                    library.select(command.preset)
                library.message = qsTr("Saved %1").arg(command.preset.name)
            } else if (command.action === "delete") {
                library.message = qsTr("Removed %1 from the library").arg(command.name)
            }
            library.loaded()
        }
    }
    Component.onCompleted: refresh()
}
