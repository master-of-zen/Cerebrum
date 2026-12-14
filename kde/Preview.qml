import QtQuick
import QtQuick.Window
import "io.github.master_of_zen.cerebrum/contents/ui"

Window {
    id: preview
    title: "Cerebrum  ·  " + scene.count + " notes  ·  P for presets  ·  H for controls"
    visible: true
    width: 1200
    height: 740
    minimumWidth: 560
    minimumHeight: 350
    color: scene.color
    property bool panelOpen: false
    property bool controlsPinned: false
    function togglePanel() {
        panelOpen = !panelOpen
        if (panelOpen) library.refresh()
        else scene.forceActiveFocus()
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
        // Give the fitted 2D graph its own space beside the editor.
        property real editing: preview.panelOpen && !spatial ? 1 : 0
        Behavior on editing { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        anchors.rightMargin: Math.round(editing * (editor.width + 32))
        anchors.bottomMargin: toolbar.visible ? Math.round(editing * 72) : 0
        interactive: true
        allowDrag: true
        style: library.current
        hideLabels: Qt.application.arguments.includes("--no-labels")
        vault: Qt.application.arguments[Qt.application.arguments.length-1]
        focus: true
        Keys.onSpacePressed: paused = !paused
        Keys.onEscapePressed: preview.panelOpen ? preview.togglePanel() : Qt.quit()
        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_L: preview.toggleLabels(); break
            case Qt.Key_P: preview.togglePanel(); break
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
            case Qt.Key_M: if(spatial) library.change("motion",(motion+1)%3); break
            }
        }
    }
    StyleEditor {
        id: editor
        library: library
        privatePreview: scene.hideLabels
        visible: preview.panelOpen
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
    // Keep the fitted graph clear. The toolbar is only part of the preview.
    Timer { id: welcome; interval: 1600; running: true }
    Item {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 82
        HoverHandler { id: nearControls }
    }
    Rectangle {
        id: toolbar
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
                model: ["2D", "3D", "Slow orbit", "Glide", "Still", "Labels", scene.paused ? "Resume" : "Pause", "Reset", "Presets"]
                Rectangle {
                    required property string modelData
                    required property int index
                    visible: (scene.spatial || index < 2 || index >= 5) && (index !== 5 || !Qt.application.arguments.includes("--no-labels"))
                    readonly property bool active: index < 2 ? index === Number(scene.spatial)
                        : index < 5 ? index === scene.motion + 2
                        : index === 5 ? scene.labelLimit > 0 : index === 8 && preview.panelOpen
                    color: active ? "#23415e" : mouse.containsMouse ? "#2e3848" : "transparent"
                    height: 32
                    width: caption.implicitWidth + 20
                    radius: 8
                    Text {
                        id: caption
                        text: modelData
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
                            else preview.togglePanel()
                        }
                    }
                }
            }
        }
    }
}
