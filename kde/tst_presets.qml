import QtQuick
import QtTest
import "io.github.master_of_zen.cerebrum/contents/ui"

Item {
    id: page
    width: 1024
    height: 720
    StyleLibrary { id: styles }
    StyledScene {
        id: scene
        style: styles.current
        anchors.fill: parent
        paused: true
    }
    StyleEditor {
        id: editor
        anchors.right: parent.right
        library: styles
    }
    TestCase {
        name: "Presets"
        when: windowShown
        function test_sharedLibrary() {
            tryCompare(styles,"busy",false)
            compare(styles.error,"")
            compare(styles.personal.length,0)
            // A skipped preset is reported without blocking the library.
            styles.notice = "Skipped a preset"
            const status = findChild(editor,"libraryStatus")
            compare(status.text,"Skipped a preset")
            verify(status.visible)
            const saveName = findChild(editor,"styleName")
            saveName.text = "Notice test"
            verify(findChild(editor,"saveStyle").enabled)
            saveName.text = ""
            styles.notice = ""
            tryCompare(scene,"count",5)
            const graph = findChild(scene,"graph")
            compare(styles.current.name,"Obsidian")
            compare(scene.color.toString(),"#23252b")
            compare(scene.nodeColor.toString(),"#bec5cd")
            compare(scene.linkColor.toString(),"#414141")
            compare(scene.minimal,true)
            const bloom = findChild(editor,"bloomSlider")
            verify(bloom.visible)
            compare(bloom.value,0)
            const skyGlow = findChild(editor,"skyGlowSlider")
            verify(!skyGlow.visible)
            const density = findChild(editor,"starDensitySlider")
            verify(!density.visible)
            compare(scene.drift,false)
            tryCompare(scene,"labelFade",0)
            compare(graph.labels.length,0)
            scene.zoomAt(512,360,1.5)
            tryCompare(scene,"labelFade",(1.5-1.15)/1.45)
            tryVerify(() => graph.labels.length > 0)
            const first = graph.labels[0]
            scene.zoomAt(first.left + first.span/2, first.top - 12, 2)
            tryCompare(scene,"labelFade",1)
            tryVerify(() => graph.labels.length > 0)
            scene.resetCamera()
            tryCompare(scene,"labelFade",0)
            mouseClick(findChild(editor,"labelsAlways"))
            tryCompare(scene,"labelFade",1)
            tryVerify(() => graph.labels.length > 0)
            scene.hideLabels = true
            compare(graph.labels.length,0)
            scene.hideLabels = false
            mouseClick(findChild(editor,"labelsOnZoom"))
            tryCompare(scene,"labelFade",0)
            const graphite = findChild(editor,"presetGraphite")
            tryVerify(() => graphite.width > 60)
            mouseClick(graphite)
            compare(scene.drift,true)
            tryVerify(() => graph.labels.length > 0)
            const before = graph.labels[0].left + graph.labels[0].span/2
            const fieldwork = findChild(editor,"presetFieldwork")
            verify(!!fieldwork)
            tryVerify(() => fieldwork.width > 60)
            mouseClick(fieldwork)
            compare(scene.color.toString(),"#f4efe4")
            compare(scene.drift,false)
            compare(scene.fps,15)
            compare(scene.labelLimit,10)
            compare(scene.labelSize,15)
            compare(scene.nodeScale,0.9)
            compare(graph.labels[0].left + graph.labels[0].span/2,before)
            styles.spatial = true
            const rose = findChild(editor,"presetRose nebula")
            tryVerify(() => rose.width > 60)
            mouseClick(rose)
            compare(scene.spatial,true)
            compare(scene.motion,1)
            compare(scene.fps,24)
            compare(scene.labelLimit,0)
            compare(scene.speed,0.65)
            compare(bloom.value,100)
            verify(skyGlow.visible)
            compare(skyGlow.value,100)
            verify(density.visible)
            compare(density.value,100)
            mouseClick(density,1,density.height/2)
            compare(graph.starDensity,0)
            compare(graph.skyGlow,1)
            mouseClick(skyGlow,1,skyGlow.height/2)
            compare(graph.skyGlow,0)
            compare(graph.bloom,1)
            mouseClick(bloom,1,bloom.height/2)
            compare(graph.bloom,0)
            styles.change("labels",4)
            const fontSize = findChild(editor,"labelSizeSlider")
            mouseClick(fontSize,fontSize.width*0.8,fontSize.height/2)
            verify(scene.labelSize > 18)
            const desiredLabelSize = scene.labelSize
            scene.hideLabels = true
            compare(scene.labelLimit,0)
            compare(styles.current.labels,4)
            scene.hideLabels = false
            const hex = findChild(editor,"linkHex")
            hex.text="#009988"
            hex.editingFinished()
            compare(scene.linkColor.toString(),"#009988")
            hex.text="#12345678"
            hex.editingFinished()
            verify(hex.rejected)
            compare(hex.text,"#009988")
            compare(scene.linkColor.toString(),"#009988")
            const slider = findChild(editor,"sizeSlider")
            mouseClick(slider,slider.width*0.75,slider.height/2)
            verify(scene.nodeScale > 1.7)
            const desiredSize = styles.current.size
            const name = findChild(editor,"styleName")
            name.text = "Aurora test"
            mouseClick(findChild(editor,"saveStyle"))
            tryCompare(styles,"busy",false)
            compare(styles.error,"")
            compare(styles.personal.length,1)
            compare(styles.current.name,"Aurora test")
            compare(editor.modified,false)
            styles.spatial=false
            compare(scene.color.toString(),"#f4efe4")
            compare(styles.saved.length,0)
            tryCompare(name,"text","")
            styles.spatial=true
            compare(styles.saved.length,1)
            tryCompare(name,"text","Aurora test")
            const saved = findChild(editor,"personal")
            compare(saved.currentIndex,0)
            styles.change("size",50)
            compare(editor.modified,true)
            const revert = findChild(editor,"revertStyle")
            tryVerify(() => revert.width > 32)
            mouseClick(revert)
            compare(styles.current.size,desiredSize)
            compare(editor.modified,false)
            const solar = findChild(editor,"presetSolar dust")
            tryVerify(() => solar.width > 60)
            mouseClick(solar)
            compare(scene.motion,2)
            compare(saved.currentIndex,-1)
            saved.forceActiveFocus()
            keyClick(Qt.Key_Down)
            tryCompare(styles.current,"name","Aurora test")
            compare(scene.linkColor.toString(),"#009988")
            compare(scene.nodeScale,desiredSize/100)
            compare(graph.bloom,0)
            compare(graph.skyGlow,0)
            compare(graph.starDensity,0)
            // A separate instance of the Plasma configuration reads the same file.
            const configComponent = Qt.createComponent("io.github.master_of_zen.cerebrum/contents/ui/config.qml")
            compare(configComponent.status, Component.Ready, configComponent.errorString())
            const settings = createTemporaryObject(configComponent, page, {cfg_Spatial:true,cfg_Vault:"/sample",cfg_Hover:true})
            verify(!!settings)
            const shared = findChild(settings,"library")
            tryCompare(shared,"busy",false)
            compare(shared.saved.length,1)
            const menu = findChild(settings,"personal")
            menu.activated(0)
            tryCompare(findChild(settings,"styleName"),"text","Aurora test")
            const style = JSON.parse(settings.cfg_SpaceStyle)
            compare(style.name,"Aurora test")
            compare(style.size,desiredSize)
            compare(style.bloom,0)
            compare(style.skyGlow,0)
            compare(style.starDensity,0)
            compare(style.labelSize,desiredLabelSize)
            compare(style.labels,4)
            compare(style.link,"#009988")
            compare(settings.cfg_Hover,true)
            compare(settings.cfg_Vault,"/sample")
            verify(!("hover" in style) && !("vault" in style))
            // The other window can write between opening and accepting a
            // confirmation, even when switching focus refreshed the list.
            editor.savePreset()
            compare(editor.confirm,"update")
            shared.change("fps",37)
            shared.save(style.name,true)
            tryCompare(shared,"busy",false)
            compare(shared.error,"")
            styles.refresh()
            tryCompare(styles,"busy",false)
            compare(styles.saved[0].fps,37)
            compare(scene.fps,24)
            compare(editor.confirm,"update")
            findChild(editor,"confirmAction").clicked()
            tryCompare(styles,"busy",false)
            verify(styles.error.includes("another window"))
            compare(scene.fps,24)
            const refresh = findChild(editor,"refreshPresets")
            verify(refresh.visible)
            refresh.clicked()
            tryCompare(styles,"busy",false)
            compare(styles.saved[0].fps,37)
            compare(styles.error,"")
            shared.change("fps",38)
            shared.save(style.name,true)
            tryCompare(shared,"busy",false)
            styles.remove(style.name)
            tryCompare(styles,"busy",false)
            verify(styles.error.includes("another window"))
            refresh.clicked()
            tryCompare(styles,"busy",false)
            compare(styles.saved[0].fps,38)
            compare(scene.fps,24)
            settings.destroy()
            wait(0)
            const remove = findChild(editor,"deleteStyle")
            mouseClick(remove)
            compare(editor.confirm,"delete")
            const cancel = findChild(editor,"cancelAction")
            tryVerify(() => cancel.width > 32)
            mouseClick(cancel)
            compare(editor.confirm,"")
            compare(styles.personal.length,1)
            mouseClick(remove)
            const confirm = findChild(editor,"confirmAction")
            tryVerify(() => confirm.width > 32)
            mouseClick(confirm)
            tryCompare(styles,"busy",false)
            compare(styles.personal.length,0)
            compare(scene.fps,24)
        }
    }
}
