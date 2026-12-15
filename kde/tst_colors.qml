import QtQuick
import QtTest
import "io.github.master_of_zen.cerebrum/contents/ui"
import "io.github.master_of_zen.cerebrum/contents/ui/Styles.js" as Styles

Item {
    id: page
    width: 1130
    height: 840
    StyleLibrary { id: styles }
    StyledScene {
        id: scene
        anchors.fill: parent
        anchors.rightMargin: 364
        style: styles.current
        showColorLegend: editor.visible && editor.editingColors
        paused: true
    }
    StyleEditor {
        id: editor
        anchors.right: parent.right
        library: styles
        privatePreview: scene.hideLabels
        colorStats: scene.colorStats
        noteCount: scene.count
    }
    TestCase {
        name: "NodeColors"
        when: windowShown
        function press(name) {
            const button = findChild(editor, name)
            verify(!!button, name)
            tryVerify(() => button.visible && button.width > 0 && button.enabled, 3000, name)
            waitForItemPolished(editor)
            wait(35)
            mouseClick(button)
        }
        function query(row, text) {
            tryVerify(() => !!findChild(editor, "groupQuery" + row), 1200, "Missing query " + row)
            const field = findChild(editor, "groupQuery" + row)
            field.text = text
            field.textEdited()
        }
        function matches(n) {
            tryVerify(() => scene.colorStats.matched === n, 3000, "Expected " + n + " colored notes")
        }
        function test_colorModes() {
            tryCompare(styles, "busy", false)
            tryCompare(scene, "count", 5)
            compare(styles.current.coloring, Styles.defaultColoring())
            compare(editor.modified, false)
            press("toggleColors")
            const plain = grabImage(scene)
            press("colorMode_automatic")
            matches(2)
            compare(scene.colorStats.categories, 1)
            compare(scene.colorStats.legend.length, 1)
            compare(scene.colorStats.legend[0].name.toLowerCase(), "sky")
            verify(!plain.equals(grabImage(scene)), "Automatic changes pixels on a paused view")
            const original = grabImage(scene)
            press("colorPalette_ink")
            tryVerify(() => !original.equals(grabImage(scene)))
            scene.hideLabels = true
            tryVerify(() => scene.colorStats.legend.length === 0)
            matches(2)
            scene.hideLabels = false
            tryVerify(() => scene.colorStats.legend.length === 1)
            const source = findChild(editor, "colorSource")
            source.activated(1)
            matches(3)
            source.activated(2)
            matches(0)
            const property = findChild(editor, "colorProperty")
            property.text = "status"
            property.textEdited()
            matches(2)
            source.activated(3)
            matches(4)
            source.activated(4)
            matches(5)
            press("colorMode_off")
            matches(0)
            verify(plain.equals(grabImage(scene)), "Off restores the same pixels and positions")
            press("revertStyle")
            compare(editor.modified, false)
            press("colorMode_groups")
            press("addGroup")
            query(0, "path:Sky/")
            matches(2)
            const hex = findChild(editor, "groupHex0")
            hex.text = "FF0099"
            hex.editingFinished()
            compare(styles.current.coloring.groups[0].color, "#ff0099")
            press("addGroup")
            query(1, "[status:active")
            tryVerify(() => !!scene.colorStats.errors[1])
            query(1, "[status:active]")
            tryVerify(() => !scene.colorStats.errors[1])
            compare(scene.colorStats.counts, [2, 0])
            press("raiseGroup1")
            tryVerify(() => scene.colorStats.counts[0] === 1)
            compare(scene.colorStats.counts, [1, 1])
            press("enableGroup0")
            tryVerify(() => scene.colorStats.counts[0] === 0)
            compare(scene.colorStats.counts, [0, 2])
            press("lowerGroup0")
            press("removeGroup1")
            tryVerify(() => scene.colorStats.counts.length === 1)
            press("addGroup")
            query(1, "tag:#journal")
            matches(3)
            const desired = styles.current.coloring
            press("addGroup")
            tryCompare(styles.current.coloring.groups, "length", 3)
            styles.save("Night classes", false)
            tryCompare(styles, "busy", false)
            compare(styles.error, "")
            compare(editor.modified, false)
            compare(styles.saved[0].coloring, desired)
            styles.spatial = true
            compare(styles.current.coloring.mode, "off")
            matches(0)
            // Wait for the 2D title fade to finish before comparing star colors.
            tryCompare(scene, "labelFade", 1)
            waitForRendering(scene, 250)
            const cosmos = grabImage(scene)
            press("copyNodeColors")
            matches(3)
            verify(!cosmos.equals(grabImage(scene)), "Grouped stars must change color")
            compare(styles.current.coloring, desired)
            press("colorMode_off")
            matches(0)
            verify(cosmos.equals(grabImage(scene)))
            styles.spatial = false
            matches(3)
            compare(styles.current.coloring, desired)

            // A separately loaded Plasma editor reads the same preset and
            // evaluates its rules without needing a second simulated graph.
            const component = Qt.createComponent("io.github.master_of_zen.cerebrum/contents/ui/config.qml")
            compare(component.status, Component.Ready, component.errorString())
            const config = createTemporaryObject(component, page, {cfg_Hover:true, cfg_Vault:""})
            const shared = findChild(config, "library")
            tryCompare(shared, "busy", false)
            compare(shared.saved.length, 1)
            findChild(config, "personal").activated(0)
            const panel = findChild(config, "styleEditor")
            panel.section = "colors"
            tryCompare(panel, "noteCount", 5)
            compare(panel.colorStats.counts, [2, 1])
            compare(JSON.parse(config.cfg_FlatStyle).coloring, desired)
            compare(Styles.desktop(config.values,false).coloring, desired)
            const search = findChild(config, "groupQuery0")
            search.text = "links:0"
            search.textEdited()
            tryVerify(() => panel.colorStats.matched === 2)
            compare(JSON.parse(config.cfg_FlatStyle).coloring.groups[0].query, "links:0")
            verify(!config.cfg_FlatStyle.includes("legend") && !config.cfg_FlatStyle.includes("stats"))
            compare(config.cfg_Hover, true)
            compare(config.cfg_Vault, "")
            config.cfg_Vault = "/nonexistent/cerebrum-test-vault"
            tryVerify(() => panel.colorProblem.length > 0)
            compare(panel.noteCount, -1)
            config.cfg_Vault = ""
            tryCompare(panel, "noteCount", 5)
            compare(panel.colorProblem, "")
            panel.section = "appearance"
            tryCompare(panel, "noteCount", -1)
            styles.remove("Night classes")
            tryCompare(styles, "busy", false)
            compare(styles.personal.length, 0)
        }
    }
}
