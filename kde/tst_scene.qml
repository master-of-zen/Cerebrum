import QtQuick
import QtTest
import "io.github.master_of_zen.cerebrum/contents/ui"

Item {
    width: 900
    height: 600
    Scene {
        id: scene
        anchors.fill: parent
        interactive: true
        allowDrag: true
        drift: false
    }
    TestCase {
        name: "Cerebrum"
        when: windowShown
        function test_scene() {
            tryCompare(scene, "count", 5, 5000)
            compare(scene.status, "")
            let flat = grabImage(scene)
            scene.motion = 2
            scene.spatial = true
            wait(300)
            const still = grabImage(scene)
            verify(!flat.equals(still), "3D switch must change the rendered scene")
            wait(200)
            verify(still.equals(grabImage(scene)), "Still camera must stay fixed")
            scene.skyGlow = 0
            tryVerify(() => !still.equals(grabImage(scene)), 2000, "Off must remove the background light")
            const dark = grabImage(scene)
            scene.starDensity = 0
            tryVerify(() => !dark.equals(grabImage(scene)), 2000, "Off must remove background stars")
            const plain = grabImage(scene)
            scene.starDensity = 0.5
            tryVerify(() => {
                const sparse = grabImage(scene)
                return !sparse.equals(plain) && !sparse.equals(dark)
            }, 2000, "Half density must render a sparser sky")
            scene.starDensity = 1
            tryVerify(() => dark.equals(grabImage(scene)), 2000, "Restoring density must restore the same stars")
            scene.skyGlow = 0.5
            tryVerify(() => {
                const dim = grabImage(scene)
                return !dim.equals(dark) && !dim.equals(still)
            }, 2000, "Sky glow should dim independently of bloom")
            scene.skyGlow = 1
            tryVerify(() => still.equals(grabImage(scene)))
            scene.bloom = 0
            tryVerify(() => !still.equals(grabImage(scene)), 2000, "Disabling bloom must remove star halos")
            const cores = grabImage(scene)
            scene.bloom = 0.5
            tryVerify(() => {
                const dimmed = grabImage(scene)
                return !dimmed.equals(cores) && !dimmed.equals(still)
            }, 2000, "Intermediate bloom must change the rendered intensity")
            scene.bloom = 1
            tryVerify(() => still.equals(grabImage(scene)))
            scene.motion = 0
            wait(350)
            verify(!still.equals(grabImage(scene)), "Orbit should move the graph")
            scene.motion = 1
            wait(300)
            verify(scene.travel > 0)
            scene.motion = 2
            let yaw = scene.yaw
            mouseDrag(scene, 15, 15, 80, 40, Qt.LeftButton)
            verify(scene.yaw !== yaw)
            mouseWheel(scene, 50, 50, 0, 120)
            verify(scene.zoom > 1)
            scene.resetCamera()
            compare(scene.zoom, 1)
            scene.spatial = false
            wait(250)
            let dot = findChild(scene, "graph").labels[0]
            let x = dot.left + dot.span/2
            let y = dot.top - 14
            mouseMove(scene,x,y)
            tryVerify(() => scene.selected >= 0)
            let node = scene.selected
            const center = () => grabImage(scene).red(Math.round(x), Math.round(y))
            tryVerify(() => center() > 220, 2000, "The hovered note is light on a dark background")
            const dark2d = scene.color
            scene.color = "#f4efe4"
            tryVerify(() => center() < 60, 2000, "The hovered note is dark on a light background")
            scene.color = dark2d
            mousePress(scene,x,y)
            wait(100)
            mouseMove(scene,x+65,y+45,10,Qt.LeftButton)
            wait(120)
            compare(scene.selected,node)
            verify(Math.abs(findChild(scene,"graph").labels[0].top - y - 59) < 4, "drag offset " + (findChild(scene,"graph").labels[0].top - y))
            mouseRelease(scene,x+65,y+45)
            scene.interactive = false
            tryCompare(scene,"selected",-1)
            scene.labelLimit = 0
            compare(findChild(scene,"graph").labels.length,0)
            scene.vault = "/nonexistent/cerebrum-test-folder"
            tryVerify(() => scene.status.startsWith("Could not"))
            scene.vault = ""
            tryCompare(scene,"count",5)
        }
    }
}
