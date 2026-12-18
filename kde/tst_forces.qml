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
        interactive: true
        allowDrag: true
    }
    StyleEditor {
        id: editor
        library: styles
        visible: false
        anchors.right: parent.right
        height: Math.min(implicitHeight, page.height - 80)
        onTuningForces: scene.holdScale = true
        onFitRequested: scene.resetCamera()
    }
    TestCase {
        name: "Forces"
        when: windowShown
        function test_fitDragZoomAndSave() {
            tryCompare(styles,"busy",false)
            tryCompare(scene,"count",5)
            mouseMove(scene,5,5)
            tryCompare(scene,"settling",false,5000)
            const graph = findChild(scene,"graph")
            compare(scene.motion,1)
            verify(scene.galaxy && scene.moving)
            compare(graph.labels.length,0)
            const turning = grabImage(scene)
            tryVerify(() => !turning.equals(grabImage(scene)), 2000, "Galaxy keeps moving after the initial solve")
            scene.paused = true
            tryCompare(scene,"moving",false)
            wait(100)
            const paused = grabImage(scene)
            wait(220)
            verify(paused.equals(grabImage(scene)), "Pause must freeze Galaxy")
            compare(graph.bloom,0)
            styles.change("bloom",100)
            tryVerify(() => !paused.equals(grabImage(scene)), 2000, "Bloom must light up paused Galaxy nodes")
            styles.change("bloom",0)
            tryVerify(() => paused.equals(grabImage(scene)), 2000, "Off must restore the original dots")
            styles.change("bloom",75)
            scene.paused = false
            editor.visible = true
            const settle = findChild(editor,"motionSettle")
            tryVerify(() => settle.visible && settle.width > 50)
            mouseClick(settle)
            compare(styles.current.motion,2)
            verify(!scene.galaxy && !scene.moving)
            compare(graph.bloom,0)
            verify(!findChild(editor,"bloomSlider").visible)
            editor.visible = false
            wait(120)
            const fitted = grabImage(scene)
            wait(200)
            verify(fitted.equals(grabImage(scene)), "Settle must leave the graph at rest")

            mouseDrag(scene,12,12,83,41,Qt.LeftButton)
            verify(scene.panX > 60 && scene.panY > 25)
            scene.resetCamera()
            compare(scene.panX,0)
            compare(scene.panY,0)
            mouseWheel(scene,512,360,0,120)
            tryCompare(scene,"labelFade",(1.5-1.15)/1.45)
            tryVerify(() => graph.labels.length > 0)
            const first = graph.labels[0]
            const x = first.left + first.span / 2
            const y = first.top - 14
            mouseMove(scene,x,y)
            tryVerify(() => scene.selected >= 0)
            const id = scene.selected
            mouseWheel(scene,x,y,0,120)
            tryCompare(scene,"zoom",2.25)
            tryVerify(() => Math.abs(graph.labels[0].left + graph.labels[0].span/2 - x) < 1)
            compare(scene.selected,id)
            mousePress(scene,x,y)
            mouseMove(scene,x+65,y+50,20,Qt.LeftButton)
            tryCompare(scene,"settling",true)
            compare(scene.selected,id)
            mouseRelease(scene,x+65,y+50)
            scene.resetCamera()
            mouseMove(scene,5,5)
            tryCompare(scene,"settling",false,5000)

            editor.visible = true
            const tab = findChild(editor,"toggleForces")
            tryVerify(() => tab.width > 60)
            mouseClick(tab)
            mouseClick(findChild(editor,"motionGalaxy"))
            verify(scene.galaxy && scene.moving)
            compare(graph.bloom,0.75)
            const slider = findChild(editor,"repelSlider")
            tryVerify(() => slider.visible && slider.width > 60 && slider.mapToItem(editor,0,0).y > 180)
            mouseClick(slider,slider.width*0.65,slider.height/2)
            const edited = scene.forces.repel
            verify(edited > 150,"Updated repulsion is " + edited)
            verify(scene.holdScale)
            compare(styles.choices[0].forces.repel,100)
            tryCompare(scene,"settling",true)
            scene.paused = true
            tryCompare(scene,"settling",false)
            compare(scene.status,"")
            scene.zoomAt(502,360,1.5)
            mouseClick(findChild(editor,"fitGraph"))
            compare(scene.zoom,1)
            verify(!scene.holdScale)
            compare(scene.forces.repel,edited)
            styles.save("Attraction test",false)
            tryCompare(styles,"busy",false)
            compare(styles.error,"")
            compare(styles.saved[0].forces.repel,edited)
            compare(styles.saved[0].motion,1)
            compare(styles.saved[0].bloom,75)
            compare(styles.saved[0].minimal,true)
            compare(editor.modified,false)
            waitForRendering(editor,250)
            mouseClick(findChild(editor,"resetForces"))
            compare(scene.forces.repel,100)
            verify(editor.modified)
            editor.pick(styles.saved[0])
            compare(scene.forces.repel,edited)
            styles.remove("Attraction test")
            tryCompare(styles,"busy",false)
            compare(styles.saved.length,0)
            scene.paused = false
            tryCompare(scene,"settling",true)
            tryCompare(scene,"settling",false,5000)
        }
    }
}
