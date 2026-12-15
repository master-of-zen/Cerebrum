import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "io.github.master_of_zen.cerebrum/contents/ui"

Rectangle {
    id: pane
    required property var session
    property alias graph: scene
    property bool expanded: false
    property bool legend: false
    readonly property bool privateSession: Qt.application.arguments.includes("--no-labels")
    property bool hiddenNames: false
    signal openFolder()
    signal showSection(string name)
    readonly property bool narrow: width < 655
    readonly property color textColor: scene.light ? "#202731" : "#e7ebf5"
    readonly property color muted: scene.light ? "#49586c" : "#aab4c6"
    color: scene.color
    clip: true
    focus: true
    function zoomBy(factor) { scene.zoomAt(scene.width / 2, scene.height / 2, factor) }
    function toggleObservatory() {
        if (activity.opened) activity.close()
        else activity.open()
    }
    function view(space) {
        session.library.spatial = space
        scene.forceActiveFocus()
    }
    StyledScene {
        id: scene
        objectName: "preview"
        anchors.fill: parent
        anchors.topMargin: spatial || pane.expanded ? 0 : Math.min(66, pane.height * .09)
        anchors.bottomMargin: spatial || pane.expanded ? 0 : Math.min(78, pane.height * .1)
        interactive: true
        allowDrag: true
        pulseLinks: pane.session.pulseLinks
        vault: pane.session.vault
        style: pane.session.library.current
        showColorLegend: pane.legend
        hideLabels: pane.privateSession || pane.hiddenNames
        focus: true
        TapHandler { onPressedChanged: if (pressed) scene.forceActiveFocus() }
        Keys.onSpacePressed: paused = !paused
        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_O: pane.toggleObservatory(); break
            case Qt.Key_M: pane.session.library.change("motion",(motion+1)%3); break
            case Qt.Key_L: if (!pane.privateSession) pane.hiddenNames = !pane.hiddenNames; break
            case Qt.Key_G: pane.showSection("colors"); break
            case Qt.Key_P: pane.showSection("appearance"); break
            case Qt.Key_2: pane.view(false); break
            case Qt.Key_3: pane.view(true); break
            case Qt.Key_R: resetCamera(); break
            case Qt.Key_Plus: case Qt.Key_Equal: pane.zoomBy(1.5); break
            case Qt.Key_Minus: pane.zoomBy(1/1.5); break
            default: event.accepted = false; return
            }
            event.accepted = true
        }
    }
    RowLayout {
        id: heading
        visible: !pane.expanded
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: pane.narrow ? 16 : 26
        anchors.rightMargin: pane.narrow ? 16 : 24
        anchors.topMargin: 18
        spacing: 10
        Rectangle {
            width: 8; height: 8; radius: 4
            color: scene.status || scene.paused ? "#eeae65" : scene.light ? "#008661" : "#6ee2be"
        }
        Text {
            color: pane.textColor
            text: scene.paused ? qsTr("Paused") : qsTr("Live preview")
            font.pixelSize: 15
            font.weight: Font.DemiBold
        }
        Rectangle { visible: !pane.narrow; width: 1; height: 15; color: pane.muted; opacity: .4; Layout.margins: 4 }
        Text {
            objectName: "counts"
            visible: !pane.narrow
            Layout.fillWidth: true
            elide: Text.ElideRight
            color: pane.muted
            font.pixelSize: 13
            text: qsTr("%1 notes   ·   %2 links").arg(scene.count.toLocaleString(Qt.locale(),"f",0))
                                                   .arg(scene.linkCount.toLocaleString(Qt.locale(),"f",0))
        }
        Item { visible: pane.narrow; Layout.fillWidth: true }
        Rectangle {
            color: "#e7141921"
            border.color: "#3a4454"
            radius: 11
            implicitWidth: views.implicitWidth + 8
            implicitHeight: 41
            RowLayout {
                id: views
                anchors.centerIn: parent
                spacing: 3
                Repeater {
                    model: ["2D", "3D"]
                    StudioButton {
                        required property int index
                        required property string modelData
                        objectName: "view" + modelData
                        text: modelData
                        glyph: index === 0 ? "graph" : "cube"
                        hint: index === 0 ? qsTr("2D graph  ·  2") : qsTr("3D constellation  ·  3")
                        quiet: true
                        selected: scene.spatial === (index === 1)
                        implicitHeight: 33
                        onClicked: pane.view(index === 1)
                    }
                }
            }
        }
    }
    StudioButton {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 50
        visible: scene.count === 0 && scene.status !== "" && pane.session.started && !pane.expanded
        text: qsTr("Choose a different folder")
        glyph: "folder"
        onClicked: pane.openFolder()
    }
    component Dash: Rectangle {
        width: 1; height: 21
        color: "#374253"
        Layout.leftMargin: 3
        Layout.rightMargin: 3
    }
    component Tool: StudioButton {
        quiet: true
        implicitHeight: 34
        onClicked: scene.forceActiveFocus()
    }
    Rectangle {
        id: bar
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: 21
        implicitWidth: controls.implicitWidth + 14
        implicitHeight: 48
        radius: 13
        color: "#f3151a23"
        border.color: "#3c4657"
        visible: !pane.expanded || controlsHover.hovered || reveal.running
        HoverHandler { id: controlsHover }
        Timer { id: reveal; interval: 1800 }
        RowLayout {
            id: controls
            anchors.centerIn: parent
            spacing: 3
            Tool {
                objectName: "pause"
                glyph: scene.paused ? "play" : "pause"
                hint: scene.paused ? qsTr("Resume preview  ·  Space") : qsTr("Pause preview  ·  Space")
                onClicked: scene.paused = !scene.paused
            }
            Dash {}
            Tool {
                objectName: "zoomOut"
                glyph: "minus"
                hint: qsTr("Zoom out  ·  −")
                onClicked: pane.zoomBy(1/1.5)
            }
            Tool {
                objectName: "scale"
                text: Math.round(scene.zoom*100)+"%"
                horizontalPadding: 2
                Layout.preferredWidth: 54
                hint: qsTr("Reset zoom")
                onClicked: pane.zoomBy(1 / scene.zoom)
            }
            Tool {
                objectName: "zoomIn"
                glyph: "plus"
                hint: qsTr("Zoom in  ·  +")
                onClicked: pane.zoomBy(1.5)
            }
            Tool {
                objectName: "fitPreview"
                glyph: "fit"
                hint: qsTr("Fit graph  ·  R")
                onClicked: scene.resetCamera()
            }
            Dash {}
            Tool {
                objectName: "hideNames"
                visible: !pane.privateSession
                glyph: pane.hiddenNames ? "eyeOff" : "eye"
                selected: pane.hiddenNames
                hint: pane.hiddenNames ? qsTr("Restore preview labels  ·  L") : qsTr("Hide names in preview only  ·  L")
                onClicked: pane.hiddenNames = !pane.hiddenNames
            }
            Tool {
                objectName: "observatory"
                glyph: "pulse"
                hint: qsTr("Observatory  ·  O")
                selected: activity.opened
                onClicked: pane.toggleObservatory()
            }
            Tool {
                objectName: "expand"
                glyph: pane.expanded ? "restore" : "expand"
                hint: pane.expanded ? qsTr("Exit full screen  ·  Esc") : qsTr("Full screen  ·  F11")
                onClicked: pane.expanded = !pane.expanded
            }
        }
    }
    Item {
        width: parent.width
        height: 88
        anchors.bottom: parent.bottom
        visible: pane.expanded
        HoverHandler { blocking: false; onHoveredChanged: if (hovered) reveal.restart() }
    }
    onExpandedChanged: {
        if (expanded) reveal.restart()
        scene.forceActiveFocus()
    }
    C.Popup {
        id: activity
        width: Math.min(352,pane.width - 24)
        height: Math.min(info.implicitHeight, info.heightLimit)
        x: (pane.width-width)/2
        y: bar.y - height - 10
        focus: true
        padding: 0
        background: null
        contentItem: Observatory {
            id: info
            objectName: "observatoryPanel"
            graph: scene
            controls: pane.session
            heightLimit: bar.y - 26
            onClosed: activity.close()
        }
        onClosed: scene.forceActiveFocus()
    }
}
