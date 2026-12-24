pragma ComponentBehavior: Bound
import QtQuick
import "native" as Native

Rectangle {
    id: scene
    color: "#181b21"
    property string vault: ""
    property bool interactive: false
    property bool allowDrag: false
    property bool noteDetails: false
    property bool drift: motion === 0
    readonly property bool galaxy: !spatial && motion === 1
    property bool spatial: false
    property bool minimal: false
    property var forces: ({})
    property var coloring: ({})
    property bool showColorLegend: false
    readonly property alias colorStats: graph.colorStats
    property int motion: 0
    property real yaw: 0
    property real pitch: 0
    property real flatZoom: 1
    property real spaceZoom: 1
    readonly property real zoom: spatial ? spaceZoom : flatZoom
    property real panX: 0
    property real panY: 0
    property bool holdScale: false
    property bool labelsAtFit: false
    property real labelFade: minimal && !labelsAtFit ? Math.max(0, Math.min(1, (zoom - 1.15) / 1.45)) : 1
    Behavior on labelFade { NumberAnimation { duration: 160 } }
    property bool paused: false
    property bool pulseLinks: true
    property real travel: 0
    property bool orbiting: false
    clip: true
    function resetCamera(both = false) {
        if (both || spatial) {
            yaw = pitch = travel = 0
            spaceZoom = 1
        }
        if (both || !spatial) {
            panX = panY = 0
            flatZoom = 1
            holdScale = false
        }
        requestFrame()
    }
    onSpatialChanged: if (ready) Qt.callLater(requestFrame)
    onMotionChanged: { travel = 0; requestFrame() }
    onPausedChanged: requestFrame()
    onForcesChanged: if (ready) Qt.callLater(requestFrame)
    onMinimalChanged: if (ready) Qt.callLater(requestFrame)
    onSpeedChanged: if (ready) Qt.callLater(requestFrame)
    property int fps: 20
    property real speed: 1
    property color nodeColor: spatial ? "#bed3fa" : "#a6b4c8"
    property color linkColor: spatial ? "#89caff" : "#93a5be"
    readonly property bool light: color.r*0.21+color.g*0.72+color.b*0.07 > 0.54
    property alias accent: graph.accent
    property alias skySize: graph.skySize
    property alias skyOrigin: graph.skyOrigin
    property alias skyGlow: graph.skyGlow
    property alias starDensity: graph.starDensity
    property real nodeScale: 1
    property real bloom: spatial ? 1 : 0
    property alias linkOpacity: graph.linkOpacity
    property alias labelLimit: graph.labelLimit
    property alias labelSize: graph.labelSize
    readonly property alias count: graph.count
    readonly property alias linkCount: graph.linkCount
    readonly property alias isolatedCount: graph.isolatedCount
    readonly property alias unresolvedCount: graph.unresolvedCount
    readonly property alias ambiguousCount: graph.ambiguousCount
    readonly property alias polling: graph.polling
    readonly property alias referenceSources: graph.referenceSources
    readonly property alias addedCount: graph.addedCount
    readonly property alias recentLinks: graph.recentLinks
    readonly property alias sharedLayout: graph.sharedLayout
    readonly property alias recalledLayout: graph.recalledLayout
    readonly property alias hasChanges: graph.hasChanges
    readonly property alias pulsing: graph.pulsing
    function replayLinks() { graph.replayLinks() }
    readonly property alias selected: graph.selected
    readonly property alias match: graph.match
    onMatchChanged: {
        if (match.count && (zoom !== 1 || holdScale || travel || panX || panY))
            resetCamera()
    }
    function findNotes(text, step = 0) { graph.findNotes(text, step) }
    readonly property alias status: graph.status
    readonly property alias unreadableNote: graph.unreadableNote
    readonly property alias loading: graph.loading
    readonly property alias retrying: graph.retrying
    readonly property alias failed: graph.failed
    // A wallpaper has no Retry button. Restart a crashed worker, but give up
    // if it keeps failing. The last graph stays on screen in the meantime.
    property bool autoRestart: false
    property int restarts: 0
    readonly property int maxRestarts: 6
    Timer {
        id: restart
        interval: 1000 * Math.pow(2, scene.restarts)
        onTriggered: {
            ++scene.restarts
            graph.restart(scene.vault)
            scene.requestFrame()
        }
    }
    Timer {
        // Only a worker that keeps running earns a fresh set of attempts.
        interval: 60000
        running: scene.restarts > 0 && !scene.failed && !scene.loading
        onTriggered: scene.restarts = 0
    }
    property bool showStatus: true
    readonly property alias settling: graph.transitioning
    property bool ready: false
    property double phase: 0
    function zoomAt(x, y, factor) {
        const next = spatial ? Math.max(0.45, Math.min(4, zoom * factor))
                             : Math.max(0.25, Math.min(16, zoom * factor))
        if (!spatial) {
            const ratio = next / zoom
            panX += (x - width / 2 - panX) * (1 - ratio)
            panY += (y - height / 2 - panY) * (1 - ratio)
        }
        if (spatial) spaceZoom = next
        else flatZoom = next
        requestFrame()
    }
    function requestFrame() {
        if (!ready || !visible) return
        const inside = interactive && (input.containsMouse || input.pressed)
        const glide = spatial && motion === 1
        const angle = yaw + (glide ? 0.32 * Math.sin(travel * 0.095) : 0)
        const tilt = pitch + (glide ? 0.16 * Math.sin(travel * 0.14) : 0)
        const magnification = zoom * (glide ? 1 + 0.86 * (1 - Math.cos(travel * 0.12)) : 1)
        graph.frame(drift ? phase : 0, inside && !orbiting ? input.mouseX : -1,
                    inside && !orbiting ? input.mouseY : -1, inside && input.pressed && !orbiting,
                    spatial, spatial ? angle : panX, spatial ? tilt : panY, magnification,
                    !spatial && !paused && forces.center !== undefined ? speed : 0,
                    forces, holdScale, galaxy && moving)
    }
    function reload() {
        restart.stop()
        restarts = 0
        graph.start(vault)
        resetCamera(true)
    }
    function retry() {
        if (!graph.retryScan()) reload()
    }
    Component.onCompleted: { ready = true; reload() }
    onVaultChanged: if (ready) reload()
    onWidthChanged: requestFrame()
    onHeightChanged: requestFrame()
    onVisibleChanged: requestFrame()
    onInteractiveChanged: requestFrame()
    readonly property bool moving: !paused && !match.count && !input.pressed && count > 0
                                   && (spatial ? motion !== 2 : count > 1 && (drift || galaxy))
    Timer {
        interval: Math.ceil(1000 / Math.min(60, Math.max(1,scene.fps)))
        running: scene.visible && (scene.moving || graph.transitioning || graph.pulsing) && !scene.status
                 && (!scene.Window.window || scene.Window.window.visible)
        repeat: true
        onTriggered: {
            if (graph.pulsing) graph.advancePulse()
            if (!scene.moving) {
                if (graph.transitioning) scene.requestFrame()
                return
            }
            if (scene.spatial) {
                if (scene.motion === 0) scene.yaw += scene.speed * interval * 0.000042
                else scene.travel += scene.speed * interval / 1000
            } else if (scene.drift) scene.phase += scene.speed * interval / 1000
            scene.requestFrame()
        }
    }
    Native.GraphItem {
        id: graph
        objectName: "graph"
        pulseEnabled: scene.pulseLinks && !scene.paused && scene.visible
        colorRequest: ({setting: scene.coloring, legend: scene.showColorLegend && scene.labelLimit > 0,
                        paths: scene.noteDetails && scene.labelLimit > 0})
        backgroundColor: scene.color
        minimal: scene.minimal
        hoverLabelOnly: scene.minimal && scene.labelFade === 0
        nodeScale: scene.nodeScale * (scene.spatial ? 1 : Math.sqrt(scene.zoom))
                   * (scene.minimal ? Math.max(0.44, Math.min(width,height) / 1000) : 1)
        nodeColor: scene.nodeColor
        bloom: scene.spatial || scene.galaxy ? scene.bloom : 0
        linkColor: scene.linkColor
        anchors.fill: parent
        onRefresh: scene.requestFrame()
        onWorkerFailed: if (scene.autoRestart && scene.restarts < scene.maxRestarts) restart.start()
    }
    Repeater {
        model: graph.labels.length
        Text {
            required property int index
            readonly property var entry: graph.labels[index]
            visible: !!entry
            text: entry?.title ?? ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            horizontalAlignment: Text.AlignHCenter
            width: entry?.span ?? 0
            x: entry?.left ?? 0
            y: entry?.top ?? 0
            font.pixelSize: scene.labelSize
            font.weight: entry?.active ? Font.DemiBold : Font.Normal
            color: scene.light ? (entry?.active ? "#101015" : "#30353c")
                               : (entry?.active ? "#ffffff" : scene.minimal ? "#dadada" : "#bfccdb")
            opacity: (entry?.opacity ?? 1) * (entry?.dim ? 0.3 : 1) * (entry?.active ? 1 : scene.labelFade)
            style: Text.Outline
            styleColor: scene.color
        }
    }
    Text {
        anchors.centerIn: parent
        visible: scene.showStatus && scene.count === 0
        width: Math.max(1, Math.min(scene.width - 30, 440))
        wrapMode: Text.Wrap
        horizontalAlignment: Text.AlignHCenter
        text: graph.status + (scene.unreadableNote ? "\n" + scene.unreadableNote : "")
        textFormat: Text.PlainText
        maximumLineCount: 4
        elide: Text.ElideRight
        color: scene.light ? "#30353c" : "#bfccdb"
        font.pixelSize: 15
    }
    MouseArea {
        id: input
        anchors.fill: parent
        enabled: scene.interactive
        hoverEnabled: enabled
        acceptedButtons: scene.allowDrag ? Qt.LeftButton : Qt.NoButton
        cursorShape: scene.allowDrag && scene.selected >= 0 ? (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.ArrowCursor
        property point lastPoint
        onPositionChanged: mouse => {
            if (pressed && scene.orbiting) {
                if (scene.spatial) {
                    scene.yaw += (mouse.x - lastPoint.x) * 0.006
                    scene.pitch = Math.max(-1.5, Math.min(1.5, scene.pitch - (mouse.y - lastPoint.y) * 0.006))
                } else {
                    scene.panX += mouse.x - lastPoint.x
                    scene.panY += mouse.y - lastPoint.y
                }
                lastPoint = Qt.point(mouse.x,mouse.y)
            }
            scene.requestFrame()
        }
        onWheel: wheel => {
            if (!scene.allowDrag) { wheel.accepted = false; return }
            const factor = scene.spatial ? Math.exp(wheel.angleDelta.y * 0.001)
                                         : Math.pow(1.5, wheel.angleDelta.y / 120)
            scene.zoomAt(wheel.x, wheel.y, factor)
        }
        onPressed: mouse => {
            scene.orbiting = scene.selected < 0
            lastPoint = Qt.point(mouse.x,mouse.y)
            scene.requestFrame()
        }
        onPressedChanged: if (!pressed) { scene.orbiting = false; scene.requestFrame() }
        onContainsMouseChanged: scene.requestFrame()
    }
}
