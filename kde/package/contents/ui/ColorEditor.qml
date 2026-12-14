import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts
import QtQuick.Dialogs
import "Styles.js" as Styles

ColumnLayout {
    id: root
    required property var library
    required property var stats
    required property int noteCount
    required property bool hideNames
    signal added()
    readonly property var setting: library.current.coloring ?? Styles.defaultColoring()
    readonly property var other: (library.spatial ? library.flat : library.space).coloring
    readonly property var groups: setting.groups
    readonly property bool automatic: setting.mode === "automatic"
    readonly property bool manual: setting.mode === "groups"
    readonly property var sources: ["folder", "tag", "property", "community", "links"]
    readonly property var accents: ["#89caff", "#ffac7f", "#7ae0be", "#bd9bff", "#ee92bc", "#f6d779"]
    readonly property color ink: "#e6edf7"
    readonly property color muted: "#a1b0c4"
    readonly property color tint: "#91ceff"
    readonly property var legend: !automatic || hideNames ? [] : stats.legend ?? []
    readonly property int pages: Math.ceil(legend.length / 6)
    property int page: 0
    onPagesChanged: page = Math.min(page, Math.max(0, pages - 1))
    onSettingChanged: page = 0
    property bool help: false
    spacing: 9

    function edit(key, value) {
        const next = Object.assign({}, setting)
        next[key] = value
        library.change("coloring", next)
    }
    function changeRow(index, fields) {
        if (index < 0 || index >= groups.length) return
        const next = groups.slice()
        next[index] = Object.assign({}, next[index], fields)
        edit("groups", next)
    }
    function moveRow(index, delta) {
        const next = groups.slice()
        const row = next.splice(index, 1)[0]
        if (delta !== 0) next.splice(index + delta, 0, row)
        edit("groups", next)
    }
    function addRow() {
        if (groups.length >= 32) return
        const row = {query:"", enabled:true, color: accents[groups.length % accents.length]}
        edit("groups", groups.concat([row]))
        Qt.callLater(() => {
            const item = rows.itemAt(groups.length - 1)
            if (item) item.focusQuery()
            root.added()
        })
    }

    component Label: Text {
        color: root.muted
        font.pixelSize: 12
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    component Chip: C.Button {
        id: chip
        property bool selected: false
        property bool danger: false
        implicitHeight: 30
        implicitWidth: Math.max(26, implicitContentWidth + 16)
        opacity: enabled ? 1 : 0.36
        hoverEnabled: true
        background: Rectangle {
            color: chip.selected ? "#23415e" : chip.hovered || chip.visualFocus ? "#34465c" : "#1d2939"
            border.color: chip.visualFocus ? root.ink : chip.selected ? "#46739a" : "transparent"
            radius: 7
        }
        contentItem: Label {
            text: chip.text
            color: chip.danger ? "#ffacac" : chip.selected ? "#bfe3ff" : root.ink
            horizontalAlignment: Text.AlignHCenter
            font.weight: Font.Medium
        }
    }
    component Field: C.TextField {
        id: field
        Layout.preferredWidth: 80
        implicitHeight: 31
        font.pixelSize: 12
        leftPadding: 8
        color: root.ink
        placeholderTextColor: "#869ab3"
        selectByMouse: true
        background: Rectangle {
            color: "#0c121b"
            radius: 7
            border.color: field.activeFocus ? root.tint : "#344256"
        }
    }
    component Hint: Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        elide: Text.ElideNone
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 5
        Repeater {
            model: [qsTr("Off"), qsTr("Automatic"), qsTr("Groups")]
            Chip {
                required property string modelData
                required property int index
                readonly property string mode: ["off", "automatic", "groups"][index]
                objectName: "colorMode_" + mode
                text: modelData
                Layout.fillWidth: true
                Layout.preferredWidth: index === 0 ? 60 : 96
                selected: root.setting.mode === mode
                onClicked: root.edit("mode", mode)
            }
        }
    }
    Hint {
        visible: !root.automatic && !root.manual
        text: qsTr("Use the preset’s original colors. Your automatic settings and groups stay available.")
    }
    Chip {
        objectName: "copyNodeColors"
        visible: root.other?.mode !== "off" && !!root.other && !Styles.equal(root.other,root.setting)
        Layout.fillWidth: true
        text: root.library.spatial ? qsTr("Use 2D node colors") : qsTr("Use 3D node colors")
        onClicked: root.library.change("coloring", Styles.coloring(root.other))
    }
    ColumnLayout {
        visible: root.automatic
        Layout.fillWidth: true
        spacing: 9
        RowLayout {
            Layout.fillWidth: true
            Label { text: qsTr("Color by"); color: root.ink; Layout.preferredWidth: 80 }
            C.ComboBox {
                id: source
                objectName: "colorSource"
                Accessible.name: qsTr("Color by")
                Layout.fillWidth: true
                Layout.preferredWidth: 140
                implicitHeight: 32
                model: [qsTr("Top-level folder"), qsTr("First tag"), qsTr("Property"), qsTr("Community"), qsTr("Link count")]
                currentIndex: root.sources.indexOf(root.setting.by)
                onActivated: i => root.edit("by", root.sources[i])
                font.pixelSize: 12
                palette.window: "#152132"
                palette.text: root.ink
                palette.buttonText: root.ink
                palette.dark: root.muted
                palette.mid: "#384656"
                palette.highlight: "#284360"
                palette.highlightedText: root.ink
                background: Rectangle {
                    color: source.down ? "#334357" : "#202d3e"
                    border.color: source.visualFocus ? root.tint : "#344256"
                    radius: 7
                }
                contentItem: Label {
                    text: source.currentText
                    leftPadding: 9
                    color: root.ink
                }
            }
        }
        RowLayout {
            visible: root.setting.by === "property"
            Layout.fillWidth: true
            Label { text: qsTr("Property"); color: root.ink; Layout.preferredWidth: 80 }
            Field {
                objectName: "colorProperty"
                Accessible.name: qsTr("Property name")
                Layout.fillWidth: true
                maximumLength: 64
                text: root.setting.property
                placeholderText: qsTr("status, type, project…")
                onTextEdited: root.edit("property", text)
            }
        }
        Hint {
            text: [qsTr("Each folder keeps its color. Notes at the vault root keep the base color."),
                   qsTr("The first tag sets the color. Tags in properties come before inline tags."),
                   qsTr("Each value gets a color. Lists use the first non-empty value."),
                   qsTr("Densely linked notes share a color. Isolated notes keep the base color."),
                   qsTr("Colors group notes by the number of incoming and outgoing links.")][source.currentIndex] ?? ""
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 5
            Repeater {
                model: [qsTr("Soft"), qsTr("Vivid"), qsTr("Ink")]
                Chip {
                    id: shade
                    required property string modelData
                    required property int index
                    readonly property string code: ["soft","vivid","ink"][index]
                    objectName: "colorPalette_" + code
                    Accessible.name: modelData
                    Layout.preferredWidth: 90
                    Layout.fillWidth: true
                    implicitHeight: 33
                    selected: root.setting.palette === code
                    onClicked: root.edit("palette", code)
                    contentItem: Item {
                        Row {
                            anchors.centerIn: parent
                            spacing: 7
                            Row {
                                spacing: -2
                                anchors.verticalCenter: parent.verticalCenter
                                Repeater {
                                    model: [["#87cbf6","#b787f6","#f6bc87"],
                                            ["#42bcf8","#9242f8","#f89842"],
                                            ["#1e6390","#571e90","#90461e"]][shade.index]
                                    Rectangle {
                                        required property string modelData
                                        width: 10; height: 10; radius: 5
                                        border.color: "#14202f"
                                        color: modelData
                                    }
                                }
                            }
                            Label { text: shade.modelData; color: root.ink }
                        }
                    }
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: root.noteCount >= 0
            spacing: 6
            RowLayout {
                Layout.fillWidth: true
                spacing: 5
                Label {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 180
                    color: root.tint
                    text: qsTr("%1 of %2 colored").arg(root.stats.matched ?? 0).arg(root.noteCount) + "  ·  "
                        + (root.stats.categories === 1 ? qsTr("1 group") : qsTr("%1 groups").arg(root.stats.categories ?? 0))
                }
                Chip {
                    visible: root.pages > 1
                    objectName: "previousColors"
                    Accessible.name: qsTr("Previous colors")
                    text: "‹"; implicitWidth: 24; implicitHeight: 24
                    enabled: root.page > 0
                    onClicked: --root.page
                }
                Label {
                    visible: root.pages > 1
                    text: (root.page + 1) + "/" + root.pages
                }
                Chip {
                    visible: root.pages > 1
                    objectName: "nextColors"
                    Accessible.name: qsTr("Next colors")
                    text: "›"; implicitWidth: 24; implicitHeight: 24
                    enabled: root.page + 1 < root.pages
                    onClicked: ++root.page
                }
            }
            Repeater {
                model: root.legend.slice(root.page * 6, (root.page + 1) * 6)
                RowLayout {
                    id: entry
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 8
                    Rectangle { width: 9; height: 9; radius: 5; color: entry.modelData.color }
                    Label {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 112
                        text: entry.modelData.name
                        color: root.ink
                        HoverHandler { id: hover }
                        C.ToolTip.visible: hover.hovered
                        C.ToolTip.delay: 500
                        C.ToolTip.text: entry.modelData.color
                    }
                    Rectangle {
                        Layout.preferredWidth: 90
                        height: 3
                        color: "#2c394c"
                        radius: 2
                        Rectangle {
                            width: parent.width * entry.modelData.count / Math.max(1,root.legend[0]?.count ?? 1)
                            height: parent.height
                            radius: 2
                            color: entry.modelData.color
                        }
                    }
                    Label {
                        text: entry.modelData.count
                        Layout.preferredWidth: 40
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
            Label {
                visible: root.stats.categories > 0 && (root.hideNames || root.stats.categories > root.legend.length)
                text: root.hideNames ? qsTr("Group names hidden") : qsTr("Showing the %1 largest groups").arg(root.legend.length)
            }
        }
    }
    ColumnLayout {
        visible: root.manual
        Layout.fillWidth: true
        spacing: 7
        RowLayout {
            Layout.fillWidth: true
            Label { Layout.fillWidth: true; text: qsTr("First matching group wins.") }
            Chip {
                visible: root.groups.length > 0
                text: root.help ? qsTr("Hide examples") : qsTr("Examples")
                onClicked: root.help = !root.help
            }
        }
        Hint {
            visible: root.help || root.groups.length === 0
            text: qsTr('path:"Daily Notes/"   ·   file:Index\ntag:#work   ·   [status:done]   ·   links:>=5\nCombine with spaces, OR or a minus sign.')
        }
        Repeater {
            id: rows
            model: root.groups.length
            ColumnLayout {
                id: row
                required property int index
                readonly property var rule: root.groups[index]
                readonly property string problem: root.stats.errors?.[index] ?? ""
                Layout.fillWidth: true
                spacing: 4
                function focusQuery() { query.forceActiveFocus() }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    C.Button {
                        id: swatch
                        objectName: "groupSwatch" + row.index
                        Accessible.name: qsTr("Group %1 color").arg(row.index + 1)
                        implicitWidth: 29
                        implicitHeight: 30
                        hoverEnabled: true
                        background: Rectangle {
                            color: "transparent"
                            border.color: swatch.visualFocus ? root.tint : "transparent"
                            radius: 7
                            Rectangle {
                                anchors.centerIn: parent
                                width: 19; height: 19; radius: 10
                                color: row.rule?.color ?? "transparent"
                                border.color: swatch.hovered ? "white" : "#557083"
                            }
                        }
                        onClicked: {
                            picker.index = row.index
                            picker.selectedColor = row.rule.color
                            picker.open()
                        }
                    }
                    Field {
                        id: query
                        objectName: "groupQuery" + row.index
                        Accessible.name: qsTr("Group %1 query").arg(row.index + 1)
                        Layout.fillWidth: true
                        maximumLength: 256
                        text: row.rule?.query ?? ""
                        opacity: row.rule?.enabled ? 1 : 0.55
                        placeholderText: qsTr("tag:#work or [status:done]")
                        onTextEdited: root.changeRow(row.index,{query:text})
                    }
                    Chip {
                        objectName: "removeGroup" + row.index
                        Accessible.name: qsTr("Delete group %1").arg(row.index + 1)
                        implicitWidth: 26
                        danger: hovered
                        text: "×"
                        onClicked: root.moveRow(row.index,0)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 5
                    Chip {
                        objectName: "enableGroup" + row.index
                        Accessible.name: qsTr("Enable group %1").arg(row.index + 1)
                        text: selected ? "✓" : "–"
                        selected: row.rule?.enabled ?? true
                        implicitWidth: 29; implicitHeight: 24
                        onClicked: root.changeRow(row.index,{enabled:!selected})
                    }
                    Field {
                        objectName: "groupHex" + row.index
                        Accessible.name: qsTr("Group %1 hex color").arg(row.index + 1)
                        Layout.preferredWidth: 83
                        implicitHeight: 26
                        maximumLength: 7
                        text: row.rule?.color ?? ""
                        onEditingFinished: {
                            if (/^#?[0-9a-fA-F]{6}$/.test(text)) root.changeRow(row.index,{color:"#"+text.slice(-6).toLowerCase()})
                            text = Qt.binding(() => row.rule?.color ?? "")
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 50
                        horizontalAlignment: Text.AlignRight
                        text: !row.rule?.enabled ? qsTr("Disabled")
                            : root.stats.counts?.[row.index] === 1 ? qsTr("1 note")
                            : root.stats.counts?.[row.index] !== undefined ? qsTr("%1 notes").arg(root.stats.counts[row.index]) : ""
                    }
                    Chip {
                        objectName: "raiseGroup" + row.index
                        Accessible.name: qsTr("Move group up")
                        enabled: row.index > 0
                        text: "↑"; implicitWidth: 26; implicitHeight: 24
                        onClicked: root.moveRow(row.index,-1)
                    }
                    Chip {
                        objectName: "lowerGroup" + row.index
                        Accessible.name: qsTr("Move group down")
                        enabled: row.index < root.groups.length - 1
                        text: "↓"; implicitWidth: 26; implicitHeight: 24
                        onClicked: root.moveRow(row.index,1)
                    }
                }
                Hint {
                    visible: row.problem !== "" && !!row.rule?.query
                    color: "#ffb29b"
                    text: row.problem
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Chip {
                objectName: "addGroup"
                text: qsTr("+ New group")
                enabled: root.groups.length < 32
                onClicked: root.addRow()
            }
            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                color: root.tint
                text: root.noteCount < 0 ? "" : qsTr("%1 of %2 colored").arg(root.stats.matched ?? 0).arg(root.noteCount)
            }
        }
    }
    ColorDialog {
        id: picker
        property int index: -1
        onAccepted: root.changeRow(index, {color:selectedColor.toString()})
    }
}
