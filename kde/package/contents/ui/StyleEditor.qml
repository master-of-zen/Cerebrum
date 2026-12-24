pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import "Styles.js" as Styles

Rectangle {
    id: editor
    required property var library
    readonly property var look: library.current
    readonly property color ink: "#e6edf7"
    readonly property color muted: "#a1b0c4"
    readonly property color tint: "#91ceff"
    property bool closable: true
    property bool embedded: false
    readonly property bool scrollable: closable || embedded
    readonly property bool compact: embedded && height < 651
    property bool naming: false
    property bool privatePreview: false
    property bool desktopHover: true
    signal closed()
    signal tuningForces()
    signal fitRequested()
    property string confirm: ""
    property var confirmationTarget: null
    property string section: "appearance"
    readonly property bool editingForces: section === "forces" && !library.spatial
    readonly property bool editingColors: section === "colors"
    readonly property bool editingAppearance: !editingForces && !editingColors
    property var colorStats: ({})
    property string colorProblem: ""
    property int noteCount: -1
    onSectionChanged: scrollToTop()
    onConfirmChanged: {
        // Refreshing the library while the prompt is open must not change
        // which version the user agreed to replace or delete.
        confirmationTarget = confirm ? personal : null
        if (confirm && scrollable) Qt.callLater(embedded ? scrollToTop : scrollToEnd)
    }
    function scrollToTop() {
        const view = scroll.contentItem as Flickable
        if (view) view.contentY = 0
    }
    function scrollToEnd() {
        const view = scroll.contentItem as Flickable
        if (view) view.contentY = Math.max(0, scroll.contentHeight-scroll.availableHeight)
    }
    function showSave() {
        confirm = ""
        naming = true
        Qt.callLater(() => {
            scrollToTop()
            nameField.forceActiveFocus()
            nameField.selectAll()
        })
    }
    function savePreset() {
        if (!saveButton.enabled) return
        if (personal) confirm = "update"
        else library.save(nameField.text,false)
    }
    function cancelSave() {
        confirm = ""
        naming = false
        syncName()
    }
    readonly property string lookName: look.name
    readonly property var personal: library.personalNamed(nameField.text)
    readonly property var original: library.choices.find(p => p.name === look.name)
    readonly property bool modified: !Styles.equal(look, original)
    implicitWidth: 352
    implicitHeight: body.implicitHeight + 32
    radius: 16
    color: embedded ? "transparent" : "#fa101721"
    border.color: "#384656"
    border.width: embedded ? 0 : 1
    clip: true
    onLookChanged: confirm = ""
    onLookNameChanged: Qt.callLater(syncName)
    function syncName() {
        nameField.text = library.saved.some(p => p.name === look.name) ? look.name : ""
    }
    Connections {
        target: editor.library
        function onSpatialChanged() { Qt.callLater(editor.syncName) }
        function onLoaded() {
            if (!nameField.text && !nameField.activeFocus) editor.syncName()
        }
    }
    Connections {
        target: Application
        function onStateChanged() {
            // Qt Quick embedded in System Settings has an offscreen window.
            if (editor.visible && Application.state === Qt.ApplicationActive)
                editor.library.refresh()
        }
    }
    function pick(preset) {
        const newLayout = !preset.spatial && Object.keys(preset.forces).some(k => preset.forces[k] !== look.forces[k])
        library.select(preset)
        if (newLayout) fitRequested()
        syncName()
    }
    component Caption: Text {
        color: editor.muted
        font.pixelSize: editor.embedded ? 13 : 12
        textFormat: Text.PlainText
    }
    component Action: C.Button {
        id: button
        property bool primary: false
        property bool warning: false
        property bool tab: false
        implicitHeight: 32
        implicitWidth: Math.max(32, label.implicitWidth+20)
        opacity: enabled ? 1 : 0.48
        hoverEnabled: true
        background: Rectangle {
            color: button.tab ? (button.hovered ? "#232e3e" : "transparent")
                : button.primary ? (editor.embedded ? "#293e56" : editor.tint)
                : button.hovered || button.activeFocus ? "#334357" : editor.embedded ? "#232b38" : "#202d3e"
            radius: button.tab ? 0 : 7
            border.color: button.visualFocus ? editor.ink : "transparent"
            Rectangle {
                visible: button.tab
                anchors.bottom: parent.bottom
                width: parent.width
                height: button.primary ? 2 : 1
                color: button.primary ? editor.tint : "#323b4a"
            }
        }
        contentItem: Caption {
            id: label
            color: button.primary ? (editor.embedded ? editor.tint : "#0a1b2d")
                : button.warning ? "#ffacac" : button.tab ? editor.muted : editor.ink
            font.weight: Font.Medium
            text: button.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
    }
    component Entry: C.TextField {
        id: field
        implicitHeight: 32
        color: editor.ink
        font.pixelSize: 12
        placeholderTextColor: "#91a1b6"
        leftPadding: 9
        background: Rectangle {
            radius: 7
            color: editor.embedded ? "#141921" : "#0c121b"
            border.color: field.activeFocus ? editor.tint : "#344256"
        }
    }
    component Range: RowLayout {
        id: range
        required property string setting
        required property string title
        required property int minimum
        required property int maximum
        property int step: 1
        property bool offAtZero: false
        property bool force: false
        readonly property int amount: force ? editor.look.forces[setting] : editor.look[setting]
        property string unit: "%"
        Layout.fillWidth: true
        spacing: 8
        Caption { text: range.title; Layout.preferredWidth: editor.embedded ? 96 : 82; color: editor.ink }
        C.Slider {
            id: slider
            objectName: range.setting + "Slider"
            Accessible.name: range.title
            Layout.fillWidth: true
            implicitHeight: 24
            from: range.minimum
            to: range.maximum
            stepSize: range.step
            snapMode: C.Slider.SnapAlways
            // The 2D label limit can arrive before the 3D maximum changes.
            // Bind to both bounds so the thumb follows the restored value.
            value: Math.max(from, Math.min(to, range.amount))
            onMoved: {
                if (range.force) {
                    editor.tuningForces()
                    const next = Object.assign({},editor.look.forces)
                    next[range.setting] = Math.round(value)
                    editor.library.change("forces",next)
                } else editor.library.change(range.setting,Math.round(value))
            }
            background: Rectangle {
                x: slider.leftPadding
                y: slider.height/2-2
                width: slider.availableWidth
                height: 4
                radius: 2
                color: "#344257"
                Rectangle { width: slider.visualPosition*parent.width; height: 4; radius: 2; color: editor.tint }
            }
            handle: Rectangle {
                x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                y: (slider.height-height)/2
                width: 13; height: 13; radius: 7
                color: slider.pressed || slider.activeFocus ? editor.ink : editor.tint
            }
        }
        Caption {
            Layout.preferredWidth: editor.embedded ? 52 : 46
            horizontalAlignment: Text.AlignRight
            color: editor.tint
            text: range.offAtZero && range.amount === 0 ? qsTr("Off") : range.amount + range.unit
        }
    }
    // Catch clicks in the panel without interfering with the preview beneath it.
    MouseArea {
        anchors.fill: parent
        enabled: editor.closable
        hoverEnabled: true
        onWheel: event => event.accepted = true
    }
    C.ScrollView {
        id: scroll
        anchors.fill: parent
        anchors.margins: editor.embedded && !editor.compact ? 20 : 16
        // Plasma already provides a scrolling page around this editor.
        wheelEnabled: editor.scrollable
        contentWidth: availableWidth
        contentHeight: body.implicitHeight
        clip: true
        C.ScrollBar.horizontal.policy: C.ScrollBar.AlwaysOff
        C.ScrollBar.vertical.policy: editor.embedded && contentHeight > availableHeight ? C.ScrollBar.AlwaysOn : C.ScrollBar.AsNeeded
        ColumnLayout {
            id: body
            width: scroll.availableWidth - (scroll.contentHeight > scroll.availableHeight ? 12 : 0)
            spacing: editor.compact ? 8 : editor.embedded ? 12 : 9
            RowLayout {
                Layout.fillWidth: true
                Caption {
                    Layout.fillWidth: true
                    text: editor.embedded ? (editor.modified && editor.original ? qsTr("Custom style") : qsTr("Presets"))
                        : editor.look.name + (editor.modified && editor.original ? qsTr("  ·  Edited") : "")
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    color: editor.ink
                }
                Action {
                    objectName: "revertStyle"
                    text: qsTr("Revert")
                    visible: !editor.embedded && editor.modified && !!editor.original
                    onClicked: editor.pick(editor.original)
                }
                Action {
                    objectName: "showSave"
                    visible: editor.embedded
                    text: editor.naming ? qsTr("Close") : qsTr("Save preset…")
                    onClicked: {
                        if (editor.naming) editor.cancelSave()
                        else editor.showSave()
                    }
                }
                Action { text: "×"; Accessible.name: qsTr("Close presets"); visible: editor.closable; onClicked: editor.closed() }
            }
            ColumnLayout {
                id: saveSlot
                visible: editor.embedded && (editor.naming || !!editor.library.error
                         || !!editor.library.warning || !!editor.library.message || !!editor.library.notice)
                Layout.fillWidth: true
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 7
                Repeater {
                    model: editor.library.builtins.filter(p => p.spatial === editor.library.spatial)
                    C.Button {
                        id: tile
                        required property var modelData
                        objectName: "preset" + modelData.name
                        Accessible.name: modelData.name
                        Layout.fillWidth: true
                        Layout.preferredWidth: 90
                        implicitHeight: editor.embedded && !editor.compact ? 86 : 76
                        padding: 0
                        background: Rectangle {
                            color: tile.modelData.background
                            radius: 9
                            border.width: !editor.embedded || tile.modelData.name === editor.look.name ? 2 : 1
                            border.color: tile.visualFocus || tile.modelData.name === editor.look.name
                                ? editor.tint : tile.hovered ? "#667890" : "#344256"
                        }
                        contentItem: Item {
                            Canvas {
                                anchors.fill: parent
                                anchors.margins: 4
                                anchors.bottomMargin: 24
                                onVisibleChanged: if (visible) requestPaint()
                                onAvailableChanged: if (available) requestPaint()
                                onWidthChanged: requestPaint()
                                onHeightChanged: requestPaint()
                                onPaint: {
                                    const ctx = getContext("2d")
                                    ctx.reset()
                                    const p = tile.modelData
                                    const pts = [[.11,.52],[.31,.27],[.43,.75],[.57,.40],[.83,.17],[.88,.73]]
                                    ctx.strokeStyle = p.link
                                    ctx.globalAlpha = p.minimal ? 1 : .56
                                    ctx.beginPath()
                                    for (const [a,b] of [[0,1],[0,2],[1,3],[2,3],[3,4],[3,5],[4,5]]) {
                                        ctx.moveTo(pts[a][0]*width,pts[a][1]*height)
                                        ctx.lineTo(pts[b][0]*width,pts[b][1]*height)
                                    }
                                    ctx.stroke()
                                    ctx.globalAlpha = 1
                                    for (let i=0;i<pts.length;i++) {
                                        const x=pts[i][0]*width, y=pts[i][1]*height
                                        const c=!p.minimal && (i===3 || i===1) ? p.accent : p.node
                                        const r=(i===3 ? 4 : i===1 ? 3 : 2)*p.size/100
                                        if(p.spatial) {
                                            const g=ctx.createRadialGradient(x,y,0,x,y,r*3)
                                            g.addColorStop(0,c)
                                            g.addColorStop(1,"transparent")
                                            ctx.fillStyle=g
                                            ctx.fillRect(x-r*3,y-r*3,r*6,r*6)
                                        }
                                        ctx.beginPath()
                                        ctx.arc(x,y,p.spatial?r*.6:r,0,Math.PI*2)
                                        ctx.fillStyle=p.spatial?"#ffffff":c
                                        ctx.fill()
                                    }
                                }
                            }
                            Caption {
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 8
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: tile.modelData.name
                                font.pixelSize: 12
                                color: tile.modelData.name === "Fieldwork" ? "#302922" : editor.ink
                            }
                        }
                        onClicked: editor.pick(modelData)
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: editor.library.saved.length > 0
                Caption { text: qsTr("Personal") }
                C.ComboBox {
                    id: saved
                    objectName: "personal"
                    Accessible.name: qsTr("Personal presets")
                    Layout.fillWidth: true
                    Layout.preferredWidth: 120
                    implicitHeight: 32
                    font.pixelSize: 12
                    palette.window: "#152132"
                    palette.text: editor.ink
                    palette.buttonText: editor.ink
                    palette.dark: editor.muted
                    palette.mid: "#384656"
                    palette.highlight: "#284360"
                    palette.highlightedText: editor.ink
                    background: Rectangle {
                        color: saved.down ? "#334357" : "#202d3e"
                        border.color: saved.visualFocus ? editor.tint : "#344256"
                        radius: 7
                    }
                    contentItem: Caption {
                        leftPadding: 9
                        text: saved.displayText
                        color: editor.ink
                        elide: Text.ElideRight
                        verticalAlignment: Text.AlignVCenter
                    }
                    visible: editor.library.saved.length > 0
                    model: editor.library.saved
                    textRole: "name"
                    currentIndex: editor.library.saved.findIndex(p => p.name === editor.look.name)
                    displayText: currentIndex < 0 ? qsTr("Choose saved style") : currentText
                    onActivated: i => editor.pick(model[i])
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: editor.embedded ? 0 : 5
                Action {
                    objectName: "toggleAppearance"
                    tab: editor.embedded
                    Layout.fillWidth: true
                    primary: editor.editingAppearance
                    text: qsTr("Appearance")
                    onClicked: editor.section = "appearance"
                }
                Action {
                    objectName: "toggleColors"
                    tab: editor.embedded
                    Layout.fillWidth: true
                    primary: editor.editingColors
                    text: qsTr("Node colors")
                    onClicked: editor.section = "colors"
                }
                Action {
                    objectName: "toggleForces"
                    tab: editor.embedded
                    visible: !editor.library.spatial
                    Layout.fillWidth: true
                    primary: editor.editingForces
                    text: qsTr("Forces")
                    onClicked: editor.section = "forces"
                }
            }
            ColorEditor {
                id: colors
                Layout.fillWidth: true
                visible: editor.editingColors
                library: editor.library
                stats: editor.colorStats
                noteCount: editor.noteCount
                hideNames: editor.privatePreview || editor.look.labels === 0
                onAdded: if (editor.scrollable) Qt.callLater(editor.scrollToEnd)
            }
            Caption {
                visible: editor.editingColors && !!editor.colorProblem
                Layout.fillWidth: true
                text: editor.colorProblem
                color: "#ffb29b"
                wrapMode: Text.Wrap
            }
            ColumnLayout {
                visible: editor.editingForces
                Layout.fillWidth: true
                spacing: 9
                Caption {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: qsTr("Center pulls notes inward. Repulsion pushes them apart. Attraction and link distance control how tightly connected notes cluster.")
                }
                Range { force:true; setting:"center"; title:qsTr("Center"); minimum:10; maximum:300; step:5 }
                Range { force:true; setting:"repel"; title:qsTr("Repulsion"); minimum:10; maximum:300; step:5 }
                Range { force:true; setting:"link"; title:qsTr("Attraction"); minimum:10; maximum:300; step:5 }
                Range { force:true; setting:"distance"; title:qsTr("Link distance"); minimum:10; maximum:300; step:5 }
                RowLayout {
                    Layout.fillWidth: true
                    Action {
                        objectName: "fitGraph"
                        visible: editor.scrollable
                        text: qsTr("Fit graph")
                        onClicked: editor.fitRequested()
                    }
                    Item { Layout.fillWidth: true }
                    Action {
                        objectName: "resetForces"
                        enabled: Object.keys(editor.look.forces).some(k => editor.look.forces[k] !== 100)
                        text: qsTr("Reset forces")
                        onClicked: {
                            editor.library.change("forces",Styles.defaults(false).forces)
                            editor.fitRequested()
                        }
                    }
                }
            }
            GridLayout {
                visible: editor.editingAppearance
                columns: 2
                columnSpacing: 10
                rowSpacing: editor.embedded ? 10 : 6
                Layout.fillWidth: true
                Repeater {
                    model: [{key:"background",title:qsTr("Background")},{key:"accent",title:qsTr("Accent")},{key:"node",title:qsTr("Nodes")},{key:"link",title:qsTr("Links")}]
                    ColumnLayout {
                        id: swatch
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 3
                        Caption { text: swatch.modelData.title }
                        RowLayout {
                            Layout.fillWidth: true
                            C.Button {
                                Accessible.name: swatch.modelData.title
                                implicitWidth: 30; implicitHeight: 30
                                background: Rectangle { color: editor.look[swatch.modelData.key]; border.color: "#637589"; radius: 7 }
                                onClicked: {
                                    picker.field = swatch.modelData.key
                                    picker.selectedColor = editor.look[picker.field]
                                    picker.open()
                                }
                            }
                            HexField {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 85
                                objectName: swatch.modelData.key + "Hex"
                                Accessible.name: swatch.modelData.title + " hex"
                                hex: editor.look[swatch.modelData.key]
                                onCommitted: color => editor.library.change(swatch.modelData.key,color)
                            }
                        }
                    }
                }
            }
            Range { visible: editor.editingAppearance; setting:"size"; title:qsTr("Node size"); minimum:50; maximum:250; step:5 }
            Range { visible: editor.editingAppearance && (editor.library.spatial || editor.look.motion === 1); setting:"bloom"; title:qsTr("Bloom"); minimum:0; maximum:200; step:5; offAtZero:true }
            Range { visible: editor.editingAppearance && editor.library.spatial; setting:"skyGlow"; title:qsTr("Sky glow"); minimum:0; maximum:200; step:5; offAtZero:true }
            Range { visible: editor.editingAppearance && editor.library.spatial; setting:"starDensity"; title:qsTr("Star density"); minimum:0; maximum:200; step:5; offAtZero:true }
            Range { visible: editor.editingAppearance; setting:"opacity"; title:qsTr("Link opacity"); minimum:0; maximum:100 }
            Range { visible: editor.editingAppearance; setting:"labels"; title:qsTr("Max labels"); minimum:0; maximum:editor.library.spatial?7:100; unit:"" }
            Range { visible: editor.editingAppearance; setting:"labelSize"; title:qsTr("Label size"); minimum:10; maximum:24; unit:" px"; enabled: editor.look.labels > 0; opacity: enabled ? 1 : .5 }
            RowLayout {
                visible: editor.editingAppearance && editor.look.minimal && editor.look.labels > 0
                Layout.fillWidth: true
                spacing: 6
                Caption { text: qsTr("Show labels"); color: editor.ink; Layout.preferredWidth: editor.embedded ? 98 : 84 }
                Action {
                    objectName: "labelsOnZoom"
                    Layout.fillWidth: true
                    text: qsTr("Hover or zoom")
                    primary: !editor.look.labelsAtFit
                    onClicked: editor.library.change("labelsAtFit",false)
                }
                Action {
                    objectName: "labelsAlways"
                    Layout.fillWidth: true
                    text: qsTr("Always")
                    primary: editor.look.labelsAtFit
                    onClicked: editor.library.change("labelsAtFit",true)
                }
            }
            Caption {
                Layout.fillWidth: true
                visible: editor.editingAppearance && text !== ""
                wrapMode: Text.Wrap
                text: editor.look.labels === 0 ? qsTr("Labels are off for the preview and wallpaper.")
                    : editor.privatePreview ? qsTr("Names are hidden in this preview only. Set Max labels to 0 to hide them on the wallpaper.")
                    : !editor.desktopHover && editor.look.minimal && !editor.look.labelsAtFit
                        ? qsTr("Turn on Desktop hover to reveal titles on the wallpaper, or choose Always.") : ""
            }
            Rectangle { visible: editor.embedded && !editor.editingColors; Layout.fillWidth: true; implicitHeight: 1; color: "#303846" }
            Caption {
                visible: editor.embedded && !editor.editingColors
                text: qsTr("Motion")
                font.pixelSize: 15
                font.weight: Font.DemiBold
                color: editor.ink
            }
            RowLayout {
                visible: !editor.editingColors
                spacing: 5
                Layout.fillWidth: true
                Repeater {
                    model: editor.library.spatial ? ["Slow orbit","Glide","Still"] : ["Slow drift","Galaxy","Settle"]
                    Action {
                        required property string modelData
                        required property int index
                        objectName: "motion" + modelData
                        Layout.fillWidth: true
                        text: modelData
                        C.ToolTip.visible: hovered && !editor.library.spatial && index === 1
                        C.ToolTip.delay: 400
                        C.ToolTip.text: qsTr("Galaxy keeps the center quiet and turns outer notes faster.")
                        primary: editor.look.motion === index
                        onClicked: editor.library.change("motion",index)
                    }
                }
            }
            Range { visible: !editor.editingColors; setting:"speed"; title:qsTr("Speed"); minimum:10; maximum:300; step:5; enabled: !editor.library.spatial || editor.look.motion !== 2; opacity: enabled ? 1 : .5 }
            Range { visible: !editor.editingColors; setting:"fps"; title:qsTr("Frame cap"); minimum:1; maximum:60; unit:" fps" }
            ColumnLayout {
                // Keep the naming controls next to Save preset in the sidebar.
                // Plasma and the original preview retain the footer layout.
                parent: editor.embedded ? saveSlot : body
                Layout.fillWidth: true
                spacing: 9
                Rectangle { visible: !editor.embedded; Layout.fillWidth: true; implicitHeight: 1; color: "#324156" }
                RowLayout {
                    Layout.fillWidth: true
                    visible: !editor.embedded || editor.naming
                    Entry {
                        id: nameField
                        Layout.fillWidth: true
                        objectName: "styleName"
                        maximumLength: 48
                        placeholderText: qsTr("Name this preset")
                        Accessible.name: qsTr("Preset name")
                        selectByMouse: true
                        onTextChanged: { editor.confirm = ""; editor.library.message = "" }
                        onAccepted: editor.savePreset()
                        Keys.onEscapePressed: event => {
                            if (editor.confirm) editor.confirm = ""
                            else if (editor.embedded) editor.cancelSave()
                            else event.accepted = false
                        }
                    }
                    Action {
                        id: saveButton
                        objectName: "saveStyle"
                        primary: true
                        text: editor.personal ? qsTr("Update") : qsTr("Save")
                        enabled: !editor.library.busy && !editor.library.warning && nameField.text.trim().length > 0
                        onClicked: editor.savePreset()
                    }
                    Action {
                        objectName: "deleteStyle"
                        text: qsTr("Delete")
                        visible: !!editor.personal
                        warning: true
                        onClicked: editor.confirm="delete"
                    }
                }
                RowLayout {
                    visible: editor.confirm !== ""
                    Layout.fillWidth: true
                    Caption { Layout.fillWidth: true; text: editor.confirm==="delete" ? qsTr("Delete preset?") : qsTr("Replace preset?") }
                    Action { objectName: "cancelAction"; text: qsTr("Cancel"); onClicked: editor.confirm="" }
                    Action {
                        objectName: "confirmAction"
                        text: qsTr("Confirm")
                        warning: true
                        enabled: !editor.library.busy
                        onClicked: {
                            if (editor.confirm==="delete") editor.library.remove(nameField.text.trim(),editor.confirmationTarget)
                            else editor.library.save(nameField.text,true,editor.confirmationTarget)
                            editor.confirm=""
                        }
                    }
                }
                Caption {
                    Layout.fillWidth: true
                    visible: !editor.embedded || !!(editor.library.error || editor.library.warning || editor.library.message || editor.library.notice)
                    wrapMode: Text.Wrap
                    color: editor.library.error || editor.library.warning ? "#ffacac"
                        : editor.library.notice && !editor.library.message ? "#ffdcc5" : editor.muted
                    objectName: "libraryStatus"
                    text: editor.library.error || editor.library.warning || editor.library.message || editor.library.notice || (editor.editingColors ? qsTr("Color settings are saved with this preset.") : editor.look.minimal && !editor.look.labelsAtFit && editor.look.labels > 0 ? qsTr("Labels fade in as you zoom.") : qsTr("Saved styles are available in preview and Plasma."))
                }
                Action {
                    objectName: "refreshPresets"
                    visible: !!editor.library.error || !!editor.library.warning
                    enabled: !editor.library.busy
                    text: qsTr("Refresh presets")
                    onClicked: { editor.confirm = ""; editor.library.refresh() }
                }
            }
        }
    }
    ColorDialog {
        id: picker
        property string field: ""
        onAccepted: editor.library.change(field,selectedColor.toString())
    }
}
