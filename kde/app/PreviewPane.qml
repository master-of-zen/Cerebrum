pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import "io.github.master_of_zen.cerebrum/contents/ui"

Rectangle {
    id: pane
    required property var session
    property alias graph: scene
    property alias finder: finder
    readonly property bool popupOpen: activity.visible || help.visible
    property bool expanded: false
    property bool legend: false
    readonly property bool privateSession: Qt.application.arguments.includes("--no-labels")
    property bool hiddenNames: false
    signal openFolder()
    signal showSection(string name)
    readonly property bool narrow: width < 620
    readonly property int unmatched: scene.unresolvedCount + scene.ambiguousCount
    readonly property bool hasGraph: scene.count > 0
    readonly property bool recovery: !scene.loading && scene.status !== ""
    readonly property color textColor: scene.light ? "#202731" : "#e7ebf5"
    readonly property color muted: scene.light ? "#49586c" : "#aab4c6"
    color: scene.color
    clip: true
    function zoomBy(factor) { scene.zoomAt(scene.width / 2, scene.height / 2, factor) }
    function toggleObservatory() {
        if (activity.opened) activity.close()
        else activity.open()
    }
    function toggleHelp() {
        if (help.opened) help.close()
        else help.open()
    }
    function view(space) {
        session.library.spatial = space
        scene.forceActiveFocus()
    }
    StyledScene {
        id: scene
        objectName: "preview"
        anchors.fill: parent
        // Keep the fitted graph and its labels clear of both control strips.
        // Only the star field extends under them.
        anchors.topMargin: finder.visible ? finder.y + finder.height + 10
            : pane.expanded ? 0 : heading.y + heading.height + 10
        anchors.bottomMargin: pane.expanded ? 0 : pane.height - bar.y + 8
        clip: !spatial
        skySize: Qt.size(pane.width, pane.height)
        skyOrigin: Qt.point(0, -y)
        showStatus: false
        interactive: true
        allowDrag: true
        noteDetails: true
        pulseLinks: pane.session.pulseLinks
        vault: pane.session.vault
        style: pane.session.library.current
        showColorLegend: pane.legend
        hideLabels: pane.privateSession || pane.hiddenNames
        focus: true
        TapHandler {
            onPressedChanged: if (pressed) {
                finder.close()
                scene.forceActiveFocus()
            }
        }
        Keys.onSpacePressed: paused = !paused
        Keys.onPressed: event => {
            if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) {
                event.accepted = false
                return
            }
            switch (event.key) {
            case Qt.Key_O: pane.toggleObservatory(); break
            case Qt.Key_Question: case Qt.Key_H: pane.toggleHelp(); break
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
        objectName: "previewHeading"
        visible: !pane.expanded && !finder.visible
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: pane.narrow ? 16 : 26
        anchors.rightMargin: pane.narrow ? 16 : 24
        anchors.topMargin: pane.height < 480 ? 10 : 18
        spacing: pane.narrow ? 7 : 10
        Rectangle {
            implicitWidth: 8; implicitHeight: 8; radius: 4
            color: scene.status || scene.paused ? "#eeae65" : scene.light ? "#008661" : "#6ee2be"
        }
        ColumnLayout {
            spacing: 3
            Layout.fillWidth: true
            RowLayout {
                Layout.fillWidth: true
                spacing: pane.narrow ? 8 : 13
                Text {
                    objectName: "previewState"
                    color: pane.textColor
                    text: scene.loading ? qsTr("Loading")
                        : scene.failed ? (pane.hasGraph ? qsTr("Last good graph") : qsTr("Vault unavailable"))
                        : !pane.hasGraph ? qsTr("Empty folder")
                        : scene.paused ? qsTr("Paused") : qsTr("Live preview")
                    font.pixelSize: pane.narrow ? 14 : 15
                    font.weight: Font.DemiBold
                }
                Rectangle { visible: counts.visible; implicitWidth: 1; implicitHeight: 15; color: pane.muted; opacity: .4 }
                Text {
                    id: counts
                    objectName: "counts"
                    visible: pane.hasGraph
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                    color: pane.muted
                    font.pixelSize: pane.narrow ? 12 : 13
                    text: (scene.count === 1 ? qsTr("1 note") : qsTr("%1 notes").arg(scene.count.toLocaleString(Qt.locale(),"f",0)))
                        + "  ·  " + (scene.linkCount === 1 ? qsTr("1 link") : qsTr("%1 links").arg(scene.linkCount.toLocaleString(Qt.locale(),"f",0)))
                }
            }
            Text {
                objectName: "previewHint"
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                elide: Text.ElideRight
                visible: pane.hasGraph && !scene.failed && text !== ""
                color: pane.muted
                font.pixelSize: 12
                text: scene.hideLabels && scene.style.labels > 0 ? qsTr("Names hidden in preview only")
                    : pane.unmatched > 0 ? qsTr("Check missing links in Observatory")
                    : !scene.linkCount ? qsTr("Link notes with [[Note name]]")
                    : scene.labelLimit > 0 && scene.minimal && !scene.labelFade
                        ? qsTr("Hover or zoom in to see titles")
                    : ""
            }
        }
        Item { visible: !pane.hasGraph; Layout.fillWidth: true }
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
    NoteFinder {
        id: finder
        objectName: "noteFinder"
        graph: scene
        anchors.top: parent.top
        anchors.topMargin: pane.height < 480 ? 10 : 18
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(650, pane.width - 32)
    }
    ColumnLayout {
        objectName: "vaultStatus"
        anchors.centerIn: parent
        width: Math.min(400, pane.width - 40)
        spacing: 10
        visible: !pane.hasGraph && (scene.loading || pane.recovery)
        Glyph {
            visible: !scene.loading
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: 30
            Layout.preferredHeight: 30
            name: scene.failed ? "alert" : "folder"
            ink: pane.muted
        }
        Text {
            Layout.fillWidth: true
            text: scene.failed ? qsTr("Check your vault folder") : scene.status
            color: pane.textColor
            font.pixelSize: 18
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
        Text {
            objectName: "vaultAdvice"
            visible: !scene.loading
            Layout.fillWidth: true
            text: scene.failed ? scene.status
                : qsTr("Add a .md file to this folder or a subfolder. Hidden files and symbolic links are skipped.")
            color: pane.muted
            font.pixelSize: 14
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
        NotePath {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            horizontalAlignment: Text.AlignHCenter
            color: pane.textColor
            text: scene.unreadableNote
        }
        RowLayout {
            visible: !scene.loading && !pane.expanded
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 6
            spacing: 10
            StudioButton {
                objectName: "retryVault"
                glyph: "reload"
                text: scene.retrying ? qsTr("Checking…") : qsTr("Retry")
                enabled: !scene.retrying
                onClicked: scene.retry()
            }
            StudioButton {
                objectName: "chooseAnother"
                primary: true
                text: qsTr("Choose folder…")
                glyph: "folder"
                onClicked: pane.openFolder()
            }
        }
    }
    Rectangle {
        objectName: "staleWarning"
        visible: pane.hasGraph && scene.failed && !pane.expanded
        anchors.top: heading.bottom
        anchors.topMargin: 12
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(540, pane.width - 32)
        height: recoveryRow.implicitHeight + 20
        radius: 9
        color: "#382d28"
        border.color: "#624433"
        RowLayout {
            id: recoveryRow
            anchors.centerIn: parent
            width: parent.width - 24
            spacing: 10
            Glyph { name: "alert"; ink: "#ffbb94" }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 4
                Text {
                    Layout.fillWidth: true
                    text: scene.status
                    color: "#ffdcc5"
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
                NotePath {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: scene.unreadableNote
                    color: "#fff2e6"
                }
            }
            StudioButton {
                objectName: "retryScan"
                text: scene.retrying ? qsTr("Checking…") : qsTr("Retry")
                enabled: !scene.retrying
                implicitHeight: 32
                onClicked: scene.retry()
            }
        }
    }
    component Dash: Rectangle {
        implicitWidth: 1; implicitHeight: 21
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
        objectName: "previewToolbar"
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottomMargin: pane.height < 480 ? 12 : 21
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
                enabled: pane.hasGraph
                glyph: scene.paused ? "play" : "pause"
                hint: scene.paused ? qsTr("Resume preview  ·  Space") : qsTr("Pause preview  ·  Space")
                onClicked: scene.paused = !scene.paused
            }
            Dash {}
            Tool {
                objectName: "zoomOut"
                enabled: pane.hasGraph && scene.zoom > (scene.spatial ? .45 : .25)
                glyph: "minus"
                hint: qsTr("Zoom out  ·  −")
                onClicked: pane.zoomBy(1/1.5)
            }
            Tool {
                objectName: "scale"
                enabled: pane.hasGraph
                text: Math.round(scene.zoom*100)+"%"
                horizontalPadding: 2
                Layout.preferredWidth: 54
                hint: qsTr("Reset zoom")
                onClicked: pane.zoomBy(1 / scene.zoom)
            }
            Tool {
                objectName: "zoomIn"
                enabled: pane.hasGraph && scene.zoom < (scene.spatial ? 4 : 16)
                glyph: "plus"
                hint: qsTr("Zoom in  ·  +")
                onClicked: pane.zoomBy(1.5)
            }
            Tool {
                objectName: "fitPreview"
                enabled: pane.hasGraph
                glyph: "fit"
                hint: qsTr("Fit graph  ·  R")
                onClicked: scene.resetCamera()
            }
            Dash {}
            Tool {
                objectName: "findNote"
                visible: !pane.privateSession
                enabled: finder.available
                glyph: "find"
                hint: qsTr("Find a note  ·  Ctrl+F")
                selected: finder.visible
                onClicked: finder.visible ? finder.close() : finder.open()
            }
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
                hint: pane.unmatched ? qsTr("Check unmatched references  ·  O") : qsTr("Observatory  ·  O")
                selected: activity.opened
                onClicked: pane.toggleObservatory()
                Rectangle {
                    visible: pane.unmatched > 0
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 3
                    width: 6; height: 6; radius: 3
                    color: "#eeae65"
                }
            }
            Tool {
                objectName: "showHelp"
                glyph: "help"
                hint: qsTr("Controls and shortcuts  ·  F1")
                selected: help.opened
                onClicked: pane.toggleHelp()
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
    PreviewHelp {
        id: help
        objectName: "previewHelp"
        anchors.centerIn: parent
        privateSession: pane.privateSession
        onClosed: scene.forceActiveFocus()
    }
}
