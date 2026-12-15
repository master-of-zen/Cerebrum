import QtCore
import QtQuick
import QtTest
import "io.github.master_of_zen.cerebrum/contents/ui"

Item {
    width: 1100
    height: 640
    StyleLibrary { id: library }
    StyledScene {
        id: scene
        anchors.fill: parent
        anchors.rightMargin: panel.width
        style: library.current
        vault: decodeURIComponent(StandardPaths.writableLocation(StandardPaths.GenericConfigLocation)
                                  .toString().replace(/^file:\/\//, "")) + "/session-vault"
    }
    Observatory {
        id: panel
        anchors.right: parent.right
        graph: scene
    }
    TestCase {
        name: "Session"
        when: windowShown
        function checkReplay(button) {
            tryVerify(() => button.visible && button.enabled)
            wait(120)
            const quiet = grabImage(scene)
            mouseClick(button)
            tryCompare(scene, "pulsing", true)
            verify(!button.enabled)
            wait(750)
            verify(!quiet.equals(grabImage(scene)), "The pulse must change the graph itself")
            tryCompare(scene, "pulsing", false, 3500)
            wait(120)
            verify(quiet.equals(grabImage(scene)), "No lingering highlight or motion")
        }

        function test_activity() {
            // Compare just the pulse pixels and restored layout without any
            // background motion.
            library.change("motion",2)
            tryCompare(scene, "count", 5)
            tryCompare(scene, "settling", false)
            compare(scene.linkCount, 3)
            verify(!scene.hasChanges && !scene.pulsing)
            const replay = findChild(panel, "replayPulse")
            const toggle = findChild(panel, "pulseToggle")
            verify(!replay.visible)
            const original = grabImage(scene)

            // test.sh edits a temporary vault after the initial frame settles.
            console.info("SESSION_ADD_LINKS")
            tryCompare(scene, "addedCount", 2)
            compare(scene.linkCount, 5)
            verify(scene.hasChanges && scene.pulsing)
            compare(scene.recentLinks, [{source: "A", target: "C"}, {source: "A", target: "D"}])
            tryCompare(scene, "pulsing", false)
            compare(scene.settling, false)
            compare(scene.addedCount, 2)
            scene.hideLabels = true
            compare(scene.recentLinks.length, 0)
            scene.hideLabels = false
            compare(scene.recentLinks.length, 2)
            checkReplay(replay)

            // Camera settings are local to each projection. Changing rendering
            // mode resends the topology but must not start another pulse.
            scene.zoomAt(25, 30, 1.5)
            const shift = scene.panX
            library.spatial = true
            library.change("motion", 2)
            compare(scene.zoom, 1)
            scene.zoomAt(40, 60, 1.2)
            tryCompare(scene, "moving", false)
            wait(250)
            verify(!scene.pulsing)
            compare(scene.addedCount, 2)
            checkReplay(replay)
            library.spatial = false
            compare(scene.zoom, 1.5)
            compare(scene.panX, shift)
            scene.resetCamera()
            compare(scene.spaceZoom, 1.2)

            mouseClick(replay)
            tryCompare(scene, "pulsing", true)
            mouseClick(toggle)
            verify(!scene.pulseLinks && !scene.pulsing)
            scene.replayLinks()
            verify(!scene.pulsing)
            mouseClick(toggle)
            verify(scene.pulseLinks && !scene.pulsing)
            scene.paused = true
            verify(!replay.enabled)
            scene.paused = false
            console.info("SESSION_UNDO")
            tryCompare(scene, "recalledLayout", true)
            verify(!scene.pulsing && !replay.visible)
            compare(scene.addedCount, 0)
            compare(scene.linkCount, 3)
            tryCompare(scene, "settling", false)
            wait(120)
            verify(original.equals(grabImage(scene)), "Undo restores the original layout")
        }

        function test_toolbar() {
            const component = Qt.createComponent("Preview.qml")
            compare(component.status, Component.Ready, component.errorString())
            const app = createTemporaryObject(component, null, {vault: "", width: 560, height: 350})
            verify(app !== null)
            const open = findChild(app.contentItem, "toolbarObservatory")
            mouseMove(app.contentItem, 5, 5)
            tryCompare(open, "enabled", false)
            mouseMove(open, open.width / 2, open.height / 2)
            tryCompare(open, "enabled", true)
            // Hovering an enabled control must keep the auto-hide strip open.
            mouseMove(open, open.width / 2 + 2, open.height / 2)
            wait(300)
            mouseClick(open)
            compare(app.panel, "observatory")
            mouseClick(findChild(app.contentItem, "toolbarPresets"))
            compare(app.panel, "presets")
            mouseClick(open)
            compare(app.panel, "observatory")
            mouseClick(open)
            verify(!app.panelOpen)
            const galaxy = findChild(app.contentItem, "toolbarGalaxy")
            verify(galaxy.visible && galaxy.active)
            mouseClick(findChild(app.contentItem, "toolbarSettle"))
            verify(!galaxy.active)
            mouseClick(galaxy)
            verify(galaxy.active)
            mouseClick(findChild(app.contentItem, "toolbar3D"))
            tryVerify(() => findChild(app.contentItem, "toolbarSlow orbit")?.active)
            mouseClick(findChild(app.contentItem, "toolbar2D"))
            tryVerify(() => findChild(app.contentItem, "toolbarGalaxy")?.active)
        }
    }
}
