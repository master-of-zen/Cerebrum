import QtQuick
import QtQuick.Window
import "io.github.master_of_zen.cerebrum/contents/ui"

Window {
    id: preview
    title: "Cerebrum  ·  " + scene.count + " notes  ·  G for colors  ·  O for observatory  ·  P for presets  ·  H for controls"
    visible: true
    width: 1200
    height: 740
    minimumWidth: 560
    minimumHeight: 350
    color: scene.color
    property string vault: Qt.application.arguments[Qt.application.arguments.length-1]
    property string panel: ""
    readonly property bool panelOpen: panel !== ""
    property bool controlsPinned: false
    function togglePanel(name = "") {
        panel = name === panel ? "" : name
        if (panel === "presets") library.refresh()
        scene.forceActiveFocus()
    }
    property int lastFlatLabels: 14
    property int lastSpaceLabels: 7
    function toggleLabels() {
        if (Qt.application.arguments.includes("--no-labels")) return
        if (library.current.labels > 0) {
            if (library.spatial) lastSpaceLabels = library.current.labels
            else lastFlatLabels = library.current.labels
            library.change("labels",0)
        } else library.change("labels",library.spatial ? lastSpaceLabels : lastFlatLabels)
    }
    StyleLibrary {
        id: library
        spatial: Qt.application.arguments.includes("--3d") || Qt.application.arguments.includes("--glide") || Qt.application.arguments.includes("--still")
        Component.onCompleted: {
            if(Qt.application.arguments.includes("--glide")) change("motion",1)
            else if(Qt.application.arguments.includes("--still")) change("motion",2)
        }
    }
    StyledScene {
        id: scene
        anchors.fill: parent
        // Keep the fitted graph clear of either side panel.
        property real editing: preview.panelOpen ? 1 : 0
        Behavior on editing { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        anchors.rightMargin: Math.round(editing * ((observatory.visible ? observatory.width : editor.width) + 32))
        anchors.bottomMargin: toolbar.visible ? Math.round(editing * 72) : 0
        clip: !spatial
        skySize: Qt.size(preview.width, preview.height)
        interactive: true
        allowDrag: true
        style: library.current
        showColorLegend: editor.visible && editor.editingColors
        hideLabels: Qt.application.arguments.includes("--no-labels")
        vault: preview.vault
        focus: true
        Keys.onSpacePressed: paused = !paused
        Keys.onEscapePressed: preview.panelOpen ? preview.togglePanel() : Qt.quit()
        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_L: preview.toggleLabels(); break
            case Qt.Key_P: preview.togglePanel("presets"); break
            case Qt.Key_G:
                if (!editor.visible || editor.editingColors) preview.togglePanel("presets")
                editor.section = "colors"
                break
            case Qt.Key_O: preview.togglePanel("observatory"); break
            case Qt.Key_H:
                if (toolbar.visible && toolbar.opacity > 0.5) {
                    preview.controlsPinned = false
                    toolbar.visible = false
                } else {
                    preview.controlsPinned = true
                    toolbar.visible = true
                }
                break
            case Qt.Key_R: resetCamera(); break
            case Qt.Key_Plus: case Qt.Key_Equal: zoomAt(width/2,height/2,1.5); break
            case Qt.Key_Minus: zoomAt(width/2,height/2,1/1.5); break
            case Qt.Key_2: library.spatial = false; break
            case Qt.Key_3: library.spatial = true; break
            case Qt.Key_M: library.change("motion",(motion+1)%3); break
            }
        }
    }
    StyleEditor {
        id: editor
        library: library
        colorStats: scene.colorStats
        noteCount: scene.count
        privatePreview: scene.hideLabels
        visible: preview.panel === "presets"
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 16
        height: Math.min(implicitHeight,preview.height-100)
        onClosed: preview.togglePanel()
        onTuningForces: scene.holdScale = true
        onFitRequested: scene.resetCamera()
        Keys.onEscapePressed: preview.togglePanel()
        Keys.forwardTo: [scene]
    }
    Observatory {
        id: observatory
        graph: scene
        visible: preview.panel === "observatory"
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 16
        heightLimit: preview.height - (toolbar.visible ? 84 : 32)
        onClosed: preview.togglePanel()
        Keys.onEscapePressed: preview.togglePanel()
        Keys.forwardTo: [scene]
    }
    // Keep the fitted graph clear. The toolbar is only part of the preview.
    Timer { id: welcome; interval: 1600; running: true }
    Item {
        // Observe the full strip even when a button underneath accepts hover.
        z: 1
        anchors.bottom: parent.bottom
        width: parent.width
        height: 82
        HoverHandler { id: nearControls; blocking: false }
    }
    Rectangle {
        id: toolbar
        readonly property var actions: [
            "2D", "3D", scene.spatial ? "Slow orbit" : "Slow drift",
            scene.spatial ? "Glide" : "Galaxy", scene.spatial ? "Still" : "Settle",
            "Labels", scene.paused ? "Resume" : "Pause", "Reset", "Presets", "Observatory"
        ]
        enabled: opacity > 0.5
        opacity: !scene.minimal || preview.controlsPinned || nearControls.hovered
                 || preview.panelOpen || welcome.running ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        scale: Math.min(1,(preview.width-16)/width)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 16
        anchors.horizontalCenter: parent.horizontalCenter
        color: "#ee121822"
        border.color: "#344154"
        radius: 13
        width: controls.width + 12
        height: 44
        Row {
            id: controls
            anchors.centerIn: parent
            spacing: 3
            Repeater {
                model: toolbar.actions.length
                Rectangle {
                    required property int index
                    readonly property string actionName: toolbar.actions[index]
                    objectName: "toolbar" + actionName
                    visible: index !== 5 || !Qt.application.arguments.includes("--no-labels")
                    readonly property bool active: index < 2 ? index === Number(scene.spatial)
                        : index < 5 ? index === scene.motion + 2
                        : index === 5 ? scene.labelLimit > 0
                        : index === 8 ? preview.panel === "presets" : index === 9 && preview.panel === "observatory"
                    color: active ? "#23415e" : mouse.containsMouse ? "#2e3848" : "transparent"
                    height: 32
                    width: caption.implicitWidth + 20
                    radius: 8
                    Text {
                        id: caption
                        text: parent.actionName
                        anchors.centerIn: parent
                        font.pixelSize: 12
                        font.weight: Font.Medium
                        color: active ? "#b5ddff" : "#c4cdd9"
                    }
                    MouseArea {
                        id: mouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (index < 2) library.spatial = index === 1
                            else if (index < 5) { library.change("motion",index - 2); scene.paused = false }
                            else if (index === 5) preview.toggleLabels()
                            else if (index === 6) scene.paused = !scene.paused
                            else if(index===7) scene.resetCamera()
                            else preview.togglePanel(index === 8 ? "presets" : "observatory")
                        }
                    }
                }
            }
        }
    }
}
