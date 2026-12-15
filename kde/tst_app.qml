import QtQuick
import QtTest
import "io.github.master_of_zen.cerebrum/contents/ui/Styles.js" as Styles

Item {
    width: 1024
    height: 720

    // No D-Bus access in the UI suite. All real wallpaper writes are exercised
    // separately on private, virtual Plasma displays.
    QtObject {
        id: fake
        property bool busy: false
        property bool installed: true
        property string error: ""
        property var screens: []
        property int writes: 0
        property int selected: -1
        property bool all: false
        signal finished(var screens, string error, int applied)
        signal outputsChanged()
        function absolutePath(path) { return path }
        function displayPath(path) { return path }
        function refresh() {
            busy = true
            Qt.callLater(() => {
                busy = false
                finished(error ? [] : screens, error, 0)
            })
        }
        function apply(index, every, settings) {
            writes++
            selected = index
            all = every
            busy = true
            Qt.callLater(() => {
                busy = false
                if (error) { finished([], error, 0); return }
                const result = JSON.parse(JSON.stringify(screens))
                for (const d of result) {
                    if (!every && d.screen !== index) continue
                    d.config = {
                        Vault:settings.vault, Spatial:settings.spatial,
                        FlatStyle:JSON.stringify(settings.flat), SpaceStyle:JSON.stringify(settings.space),
                        Hover:settings.hover, PulseLinks:settings.pulseLinks
                    }
                }
                screens = result
                finished(screens,"",every ? screens.length : 1)
            })
        }
    }
    TestCase {
        name: "DesktopApp"
        when: windowShown
        property var app
        property var scene
        property var session
        function init() {
            const style = Styles.defaults(false)
            style.coloring.mode = "automatic"
            style.speed = 120
            fake.screens = [
                {screen:0,id:7,connector:"HDMI-1",plugin:"org.kde.image"},
                {screen:1,id:18,connector:"DP-2",config:{
                    Vault:"", Hover:true, PulseLinks:false, Spatial:false,
                    FlatStyle:JSON.stringify(style), SpaceStyle:JSON.stringify(Styles.defaults(true))
                }}]
            fake.writes = 0
            fake.error = ""
            fake.installed = true
        }
        function openApp(props = {}) {
            const c = Qt.createComponent("App.qml")
            compare(c.status, Component.Ready, c.errorString())
            app = createTemporaryObject(c, null, Object.assign({width:1152,height:780,desktop:fake}, props))
            verify(!!app)
            scene = findChild(app.contentItem,"preview")
            session = findChild(app,"session")
            tryCompare(session,"started",true)
            if (!props.startupVault) tryCompare(scene,"count",5)
            waitForRendering(scene,400)
        }
        function button(name) {
            const b = findChild(app.contentItem,name) || findChild(app,name)
                   || findChild(findChild(app,"displayOptions").contentItem,name)
            verify(!!b, "Missing " + name)
            return b
        }
        function click(name) {
            const b = button(name)
            tryVerify(() => b.visible && b.enabled && b.width > 0 && b.height > 0, 1500, name + " is not clickable")
            waitForRendering(app.contentItem, 80)
            mouseClick(b, b.width/2, b.height/2)
        }
        function test_displayDrafts() {
            openApp()
            compare(session.index,1)
            verify(session.current)
            verify(session.hover && !scene.pulseLinks)
            compare(scene.coloring.mode,"automatic")
            compare(scene.speed,1.2)
            click("zoomIn")
            compare(scene.zoom,1.5)
            click("fitPreview")
            compare(scene.zoom,1)
            click("pause")
            verify(scene.paused)
            click("hideNames")
            verify(scene.hideLabels && button("styleEditor").privatePreview)
            compare(scene.labelLimit, 0)
            compare(session.library.flat.labels, 100)
            click("hideNames")
            compare(scene.labelLimit, 100)
            verify(!session.edited)
            click("pause")
            click("desktopHover")
            click("linkPulses")
            verify(!session.hover && scene.pulseLinks)
            click("view3D")
            verify(scene.spatial && session.edited)
            click("presetRose nebula")
            compare(session.library.current.name,"Rose nebula")
            click("displayMenu")
            click("selectDisplay0")
            compare(session.index,0)
            verify(!scene.spatial && !session.current)
            click("presetGraphite")
            click("displayMenu")
            click("selectDisplay1")
            compare(session.index,1)
            verify(scene.spatial && session.edited)
            compare(session.library.current.name,"Rose nebula")
            compare(fake.writes,0)
            click("applyWallpaper")
            tryVerify(() => !fake.busy && session.current)
            compare(fake.writes,1)
            verify(!fake.all && fake.selected === 1)
            verify(!fake.screens[0].config && fake.screens[1].config.Spatial)
            compare(JSON.parse(fake.screens[1].config.FlatStyle).speed,120)
            session.select(0)
            compare(session.library.current.name,"Graphite")
            verify(session.edited)
            click("revertDraft")
            compare(session.library.current.name,"Obsidian")
        }
        function test_applyAllIsExplicit() {
            openApp()
            click("view3D")
            click("moreTargets")
            click("applyAll")
            click("cancel")
            compare(fake.writes,0)
            click("moreTargets")
            click("applyAll")
            click("continueAction")
            tryCompare(fake,"writes",1)
            tryCompare(session,"applying",false)
            verify(fake.all)
            compare(fake.screens[0].config,fake.screens[1].config)
            session.select(0)
            verify(scene.spatial && session.current)
        }
        function test_observatoryAndPresets() {
            openApp()
            click("observatory")
            const info = button("observatoryPanel")
            tryVerify(() => info.visible && info.height > 160 && info.width >= 300)
            click("pulseToggle")
            verify(scene.pulseLinks && session.edited)
            info.closed()
            tryCompare(info,"visible",false)
            click("showSave")
            const field = button("styleName")
            tryVerify(() => field.visible && field.focus && field.mapToItem(app.contentItem,0,0).y < 160)
            field.text = "Desktop test"
            click("saveStyle")
            tryCompare(session.library,"busy",false)
            compare(session.library.current.name,"Desktop test")
            compare(fake.writes,0)
            click("deleteStyle")
            click("confirmAction")
            tryCompare(session.library,"busy",false)
            compare(session.library.saved.length,0)
        }
        function test_recoveryAndOfflinePreview() {
            fake.error = "Not connected"
            openApp()
            verify(!button("applyWallpaper").enabled)
            compare(session.problem,"Not connected")
            click("view3D")
            verify(scene.spatial)
            fake.error = ""
            click("refresh")
            tryVerify(() => session.current)
            fake.outputsChanged()
            verify(!button("applyWallpaper").enabled)
            click("refresh")
            tryVerify(() => session.current)
            click("linkPulses")
            fake.error = "Test error"
            click("applyWallpaper")
            tryCompare(session,"problem","Test error")
            verify(session.edited && session.pulseLinks)
            fake.error = ""
            click("refresh")
            click("cancel")
            verify(session.edited)
            click("refresh")
            click("continueAction")
            tryVerify(() => session.current)
            verify(!session.pulseLinks)
        }
        function test_badVaultAndCompactLayout() {
            fake.screens = [fake.screens[0]]
            openApp({useStartupVault:true, startupVault:"/no-such-cerebrum-vault", width:852,height:516})
            tryVerify(() => scene.status.startsWith("Could not"))
            verify(!button("applyWallpaper").enabled && !button("moreTargets").visible)
            click("vaultMenu")
            click("useSample")
            tryCompare(scene,"count",5)
            verify(button("applyWallpaper").enabled)
            verify(button("sidebar").width < app.width * .44)
            click("toggleForces")
            compare(button("styleEditor").section,"forces")
            click("toggleColors")
            click("colorMode_automatic")
            compare(scene.coloring.mode,"automatic")
            compare(fake.writes,0)
        }
    }
}
