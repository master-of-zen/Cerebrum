import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C

// Session details stay in the preview. Nothing here is written to a preset.
Rectangle {
    id: panel
    required property var graph
    property var controls: graph
    signal closed()
    property real heightLimit: Infinity
    readonly property bool compact: heightLimit < 410
    readonly property int inset: compact ? 10 : 16
    readonly property color ink: "#e6edf7"
    readonly property color muted: "#a1b0c4"
    readonly property color accent: "#91ceff"
    color: "#fa101721"
    border.color: "#384656"
    radius: 16
    implicitWidth: 352
    implicitHeight: body.implicitHeight + 2 * inset
    height: Math.min(implicitHeight, heightLimit)
    clip: true

    component Label: Text {
        textFormat: Text.PlainText
        color: panel.ink
        font.pixelSize: 13
        elide: Text.ElideRight
    }
    component Caption: Label {
        color: panel.muted
        font.pixelSize: 12
    }
    component Action: C.Button {
        id: button
        implicitHeight: 32
        implicitWidth: Math.max(32, textLabel.implicitWidth + 22)
        hoverEnabled: true
        opacity: enabled ? 1 : 0.5
        background: Rectangle {
            color: button.hovered || button.activeFocus ? "#334357" : "#202d3e"
            border.color: button.visualFocus ? panel.accent : "transparent"
            radius: 7
        }
        contentItem: Label {
            id: textLabel
            text: button.text
            color: panel.accent
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    C.ScrollView {
        id: scroll
        anchors.fill: parent
        anchors.margins: panel.inset
        clip: true
        contentWidth: availableWidth
        C.ScrollBar.horizontal.policy: C.ScrollBar.AlwaysOff
        C.ScrollBar.vertical.policy: contentHeight > height ? C.ScrollBar.AlwaysOn : C.ScrollBar.AlwaysOff
        ColumnLayout {
            id: body
            width: scroll.availableWidth
            spacing: panel.compact ? 7 : 14
            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    text: qsTr("Observatory")
                    font.pixelSize: 18
                    font.weight: Font.Medium
                }
                Action {
                    text: "×"
                    Accessible.name: qsTr("Close observatory")
                    onClicked: panel.closed()
                }
            }
            Caption {
                visible: panel.compact
                text: qsTr("%1 notes  ·  %2 links").arg(panel.graph.count).arg(panel.graph.linkCount)
            }
            RowLayout {
                visible: !panel.compact
                Layout.fillWidth: true
                spacing: 16
                Repeater {
                    model: [qsTr("Notes"), qsTr("Links")]
                    ColumnLayout {
                        required property string modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredWidth: 140
                        spacing: 1
                        Label {
                            font.pixelSize: 24
                            text: (parent.index === 0 ? panel.graph.count : panel.graph.linkCount).toLocaleString(Qt.locale(), "f", 0)
                        }
                        Caption { text: parent.modelData }
                    }
                }
            }
            Rectangle { visible: !panel.compact; Layout.fillWidth: true; height: 1; color: "#2e3c50" }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Label {
                    text: panel.graph.recalledLayout ? qsTr("Earlier layout restored")
                        : panel.graph.sharedLayout ? qsTr("Started from another open view")
                        : qsTr("Session layout")
                    font.weight: Font.Medium
                }
                Caption {
                    Layout.fillWidth: true
                    visible: !panel.compact
                    text: qsTr("Positions stay in memory. Dragging and camera changes affect only this view.")
                    wrapMode: Text.Wrap
                }
            }
            Rectangle { visible: !panel.compact; Layout.fillWidth: true; height: 1; color: "#2e3c50" }
            RowLayout {
                Layout.fillWidth: true
                Label { text: qsTr("Pulse new links"); Layout.fillWidth: true }
                C.Switch {
                    id: toggle
                    objectName: "pulseToggle"
                    Accessible.name: qsTr("Pulse new links")
                    padding: 0
                    checked: panel.controls.pulseLinks
                    onToggled: panel.controls.pulseLinks = checked
                    indicator: Rectangle {
                        implicitWidth: 38
                        implicitHeight: 22
                        radius: 11
                        color: toggle.checked ? panel.accent : "#43526a"
                        border.color: toggle.visualFocus ? "white" : "transparent"
                        Rectangle {
                            width: 16; height: 16; radius: 8; y: 3
                            x: toggle.checked ? 19 : 3
                            color: toggle.checked ? "#102032" : panel.ink
                        }
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: panel.compact ? 4 : 8
                Caption {
                    Layout.fillWidth: true
                    text: !panel.graph.hasChanges ? qsTr("No changes since this view opened.")
                        : panel.graph.addedCount === 0 ? qsTr("No links added in the latest change.")
                        : panel.graph.addedCount === 1 ? qsTr("Latest change  ·  1 new link")
                        : qsTr("Latest change  ·  %1 new links").arg(panel.graph.addedCount)
                }
                Repeater {
                    model: panel.graph.recentLinks
                    RowLayout {
                        required property var modelData
                        spacing: 8
                        Layout.fillWidth: true
                        Label { Layout.fillWidth: true; Layout.preferredWidth: 1; text: parent.modelData.source }
                        Label { color: panel.accent; text: "→" }
                        Label { Layout.fillWidth: true; Layout.preferredWidth: 1; text: parent.modelData.target }
                    }
                }
                Caption {
                    visible: panel.graph.addedCount > panel.graph.recentLinks.length
                    text: panel.graph.labelLimit === 0 ? qsTr("Titles hidden")
                        : qsTr("And %1 more").arg(panel.graph.addedCount - panel.graph.recentLinks.length)
                }
            }
            Action {
                objectName: "replayPulse"
                visible: panel.graph.addedCount > 0
                Layout.fillWidth: true
                enabled: panel.graph.pulseLinks && !panel.graph.paused && !panel.graph.pulsing
                text: panel.graph.pulsing ? qsTr("Pulsing…") : qsTr("Replay pulse")
                onClicked: panel.graph.replayLinks()
            }
        }
    }
}
