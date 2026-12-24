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
        readonly property string configDir: decodeURIComponent(
            StandardPaths.writableLocation(StandardPaths.GenericConfigLocation)
            .toString().replace(/^file:\/\//, ""))
        vault: configDir + "/session-vault"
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
            tryCompare(scene, "settling", false)
            const quiet = grabImage(scene)
            mouseClick(button)
            tryCompare(scene, "pulsing", true)
            verify(!button.enabled)
            wait(750)
            verify(!quiet.equals(grabImage(scene)), "The pulse must change the graph itself")
            tryCompare(scene, "pulsing", false, 3500)
            // The final redraw is queued after pulsing changes to false.
            tryVerify(() => quiet.equals(grabImage(scene)), 1000,
                      "No lingering highlight or motion in " + (scene.spatial ? "3D" : "2D"))
        }

        function test_activity() {
            // Compare just the pulse pixels and restored layout without any
            // background motion.
            library.change("motion",2)
            tryCompare(scene, "count", 5)
            tryCompare(scene, "settling", false)
            tryCompare(scene, "labelFade", 0)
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
            // Switching from the minimal view fades in the 3D labels. Capture
            // the replay baseline only once that animation has finished.
            tryCompare(scene, "labelFade", 1)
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
            tryCompare(scene, "labelFade", 0)
            verify(original.equals(grabImage(scene)), "Undo restores the original layout")
        }

        function test_recoveryAndSearch() {
            library.spatial = false
            library.change("motion", 2)
            scene.vault = scene.configDir + "/recovery-vault"
            tryCompare(scene, "count", 5)
            tryCompare(scene, "labelFade", 0)
            scene.findNotes("b")
            compare(scene.match.title, "B")
            compare(scene.match.number, 1)
            console.info("SESSION_INSERT")
            tryCompare(scene, "count", 6)
            compare(scene.unresolvedCount, 1)
            compare(scene.referenceSources, [{title:"AB", unresolved:1, ambiguous:0}])
            tryVerify(() => findChild(panel, "sourceTitle")?.text === "AB")
            compare(scene.match.title, "B")
            compare(scene.match.number, 2)
            console.info("SESSION_REMOVE")
            tryCompare(scene, "count", 5)
            compare(scene.match.count, 1)
            compare(scene.match.title, "AB")
            compare(scene.unresolvedCount, 2)
            compare(panel.sources.length, 2)
            scene.hideLabels = true
            compare(panel.sources.length, 0)
            compare(scene.unresolvedCount, 2)
            scene.hideLabels = false
            compare(panel.sources.length, 2)
            tryCompare(scene, "settling", false)
            scene.findNotes("")
            const before = grabImage(scene)
            console.info("SESSION_BAD_NOTE")
            tryCompare(scene, "failed", true)
            verify(scene.status.includes("UTF-8"))
            compare(scene.unreadableNote,"")
            scene.noteDetails = true
            tryCompare(scene,"unreadableNote","AB.md")
            scene.hideLabels = true
            compare(scene.unreadableNote,"")
            scene.hideLabels = false
            tryCompare(scene,"unreadableNote","AB.md")
            compare(scene.count, 5)
            verify(before.equals(grabImage(scene)), "A bad edit keeps the last good graph")
            scene.retry()
            verify(scene.retrying)
            tryCompare(scene,"retrying",false)
            verify(scene.failed && scene.count === 5)
            verify(before.equals(grabImage(scene)), "Retrying keeps the last good graph")
            console.info("SESSION_FIX_NOTE")
            tryCompare(scene, "failed", false)
            compare(scene.status, "")
            compare(scene.unreadableNote,"")
            verify(before.equals(grabImage(scene)), "Recovery preserves the existing layout")
            console.info("SESSION_BAD_NOTE")
            tryCompare(scene, "failed", true)
            scene.reload()
            tryVerify(() => scene.failed && scene.count === 0 && !scene.loading)
            compare(scene.unreadableNote,"AB.md")
            console.info("SESSION_FIX_NOTE")
            tryCompare(scene, "count", 5)
            compare(scene.status, "")
            compare(scene.unreadableNote,"")
            verify(!scene.hasChanges && !scene.pulsing)
            scene.noteDetails = false
            console.info("SESSION_CHECK_SOURCES")
            tryCompare(panel, "pages", 2)
            compare(panel.sources.length, 4)
            const next = findChild(panel, "nextSources")
            const previous = findChild(panel, "previousSources")
            tryVerify(() => next.visible && next.enabled && !previous.enabled)
            waitForRendering(panel, 200)
            mouseClick(next)
            tryCompare(panel, "page", 1)
            tryVerify(() => findChild(panel, "sourceTitle")?.text === "E")
            verify(previous.enabled && !next.enabled)
            scene.hideLabels = true
            compare(panel.sources.length, 0)
            compare(panel.page, 0)
            verify(!next.visible)
            scene.hideLabels = false
            tryVerify(() => findChild(panel, "sourceTitle")?.text === "A")
        }

        function test_workerRestart() {
            library.spatial = false
            library.change("motion", 2)
            scene.vault = scene.configDir + "/crash-vault"
            tryCompare(scene, "count", 2)
            tryCompare(scene, "settling", false)
            console.info("SESSION_KILL_WORKER")
            tryCompare(scene, "failed", true)
            wait(1500)
            verify(scene.failed && scene.count === 2, "Previews wait for an explicit retry")
            scene.reload()
            tryCompare(scene, "count", 2)
            tryCompare(scene, "settling", false)

            scene.autoRestart = true
            console.info("SESSION_KILL_WORKER")
            tryCompare(scene, "failed", true)
            compare(scene.count, 2)
            tryCompare(scene, "restarts", 1)
            compare(scene.count, 2)
            tryVerify(() => !scene.failed && !scene.loading)
            console.info("SESSION_CRASH_EDIT")
            tryCompare(scene, "count", 3)
            scene.restarts = scene.maxRestarts
            console.info("SESSION_KILL_WORKER")
            tryCompare(scene, "failed", true)
            wait(1500)
            verify(scene.failed && scene.count === 3, "A worker that keeps failing is left stopped")
            scene.reload()
            compare(scene.restarts, 0)
            tryCompare(scene, "count", 3)
            scene.autoRestart = false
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
            const preview = findChild(app.contentItem, "standaloneScene")
            const toolbar = findChild(app.contentItem, "standaloneToolbar")
            tryVerify(() => preview.y + preview.height <= toolbar.y)
            mouseClick(findChild(app.contentItem, "toolbar2D"))
            tryVerify(() => findChild(app.contentItem, "toolbarGalaxy")?.active)
        }
    }
}
