import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C

Rectangle {
    id: finder
    required property var graph
    readonly property bool available: graph.labelLimit > 0 && graph.count > 0 && !graph.failed
    readonly property var match: graph.match
    visible: false
    implicitHeight: result.visible ? 66 : 42
    color: "#f3151a23"
    radius: 11
    border.color: "#42536a"

    function open() {
        if (!available) return
        visible = true
        field.forceActiveFocus()
        field.selectAll()
    }
    function close() {
        if (!visible) return
        field.clear()
        visible = false
        graph.forceActiveFocus()
    }
    function step(direction) {
        graph.findNotes(field.text, direction)
        field.forceActiveFocus()
    }
    onAvailableChanged: if (!available) close()
    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 5
        spacing: 4
        C.TextField {
            id: field
            objectName: "findQuery"
            Layout.fillWidth: true
            Layout.preferredWidth: 200
            Layout.minimumWidth: 80
            implicitHeight: 32
            color: "#edf2ff"
            font.pixelSize: 13
            placeholderText: qsTr("Find by title or path")
            Accessible.name: placeholderText
            placeholderTextColor: "#a1b0c4"
            selectByMouse: true
            background: Rectangle { radius: 7; color: "#202c3c"; border.color: field.activeFocus ? "#91caff" : "#344257" }
            onTextChanged: finder.graph.findNotes(text)
            Keys.onUpPressed: finder.step(-1)
            Keys.onDownPressed: finder.step(1)
            Keys.onEscapePressed: finder.close()
            onAccepted: finder.step(1)
        }
        Text {
            objectName: "findCount"
            Layout.leftMargin: 6
            Layout.rightMargin: 5
            font.pixelSize: 13
            color: finder.match.count ? "#a8d8ff" : "#ffbb94"
            text: !field.text.trim() ? "" : finder.match.count
                ? qsTr("%1 of %2").arg(finder.match.number).arg(finder.match.count) : qsTr("No matches")
        }
        StudioButton {
            objectName: "previousNote"
            enabled: finder.match.count > 1
            glyph: "up"
            hint: qsTr("Previous match  ·  ↑")
            implicitHeight: 32
            quiet: true
            onClicked: finder.step(-1)
        }
        StudioButton {
            objectName: "nextNote"
            enabled: finder.match.count > 1
            glyph: "down"
            hint: qsTr("Next match  ·  ↓")
            implicitHeight: 32
            quiet: true
            onClicked: finder.step(1)
        }
        StudioButton {
            objectName: "closeFinder"
            glyph: "close"
            hint: qsTr("Close search  ·  Esc")
            implicitHeight: 32
            quiet: true
            onClicked: finder.close()
        }
    }
    RowLayout {
        id: result
        visible: finder.match.count > 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        anchors.bottomMargin: 7
        spacing: 12
        NotePath {
            objectName: "findPath"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: finder.match.path ?? ""
        }
        Text {
            font.pixelSize: 13
            color: "#a8d8ff"
            text: !finder.match.count ? "" : finder.match.links === 1
                ? qsTr("1 link") : qsTr("%1 links").arg(finder.match.links)
        }
    }
}
