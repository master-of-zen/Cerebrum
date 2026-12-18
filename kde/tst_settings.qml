import QtQuick
import QtTest
import "io.github.master_of_zen.cerebrum/contents/ui/Styles.js" as Styles

Item {
    width: 720
    height: 720
    TestCase {
        name: "Settings"
        when: windowShown
        function test_legacyGraphite() {
            const old = {spatial:false, name:"Graphite", background:"#181b21", accent:"#89caff",
                node:"#a6b4c8", link:"#93a5be", size:100, opacity:23, labels:14,
                fps:20, motion:0, speed:100}
            const restored = Styles.desktop({FlatStyle:JSON.stringify(old)},false)
            compare(restored.name,"Graphite")
            compare(restored.minimal,false)
            compare(restored.motion,0)
            compare(restored.bloom,0)
            compare(Styles.desktop({SpaceStyle:'{"spatial":true}'},true).bloom,100)
            compare(Styles.sanitized({bloom:0},true).bloom,0)
            compare(Styles.sanitized({bloom:255},true).bloom,200)
            compare(Styles.sanitized({},true).skyGlow,100)
            compare(Styles.sanitized({skyGlow:0},true).skyGlow,0)
            compare(Styles.sanitized({skyGlow:255},true).skyGlow,200)
            compare(Styles.sanitized({},true).starDensity,100)
            compare(Styles.sanitized({starDensity:0},true).starDensity,0)
            compare(Styles.sanitized({starDensity:255},true).starDensity,200)
            compare(restored.labelSize,13)
            compare(restored.background,old.background)
            compare(restored.forces,Styles.defaults(false).forces)
            compare(restored.coloring,Styles.defaultColoring())
            old.forces = {center: 150, repel: 420, link: "300", distance: 0}
            const partial = Styles.desktop({FlatStyle:JSON.stringify(old)},false)
            compare(partial.forces,{center:150,repel:100,link:100,distance:100})
        }
        function test_recoverColorSettings() {
            const restored = Styles.coloring({
                mode:"unknown", by:"unknown", property:4, palette:"unknown",
                groups:[null, {query:"bad", color:"unknown"}, {query:"file:Sky", color:"#4030af", vault:"/path"}]
            })
            compare(restored.mode, "off")
            compare(restored.by, "folder")
            compare(restored.palette, "soft")
            compare(restored.groups,[{query:"file:Sky",color:"#4030af",enabled:true}])
            const maxed = Styles.coloring({
                mode:"groups", property:"x".repeat(100),groups:Array(40).fill({query:"y".repeat(300), color:"#ffffff"})
            })
            compare(maxed.groups.length, 32)
            compare(maxed.groups[0].query.length, 256)
            compare(maxed.property.length, 64)
        }
        function test_invalidDesktopValues() {
            const settings = {SpaceStyle: JSON.stringify({
                spatial:true, name:"Recovered", size:800, labels:20, fps:0,
                background:"invalid", labelSize: null, vault:"/not-a-style", hover:true
            })}
            const style = Styles.desktop(settings,true)
            compare(style.name,"Recovered")
            compare(style.size,250)
            compare(style.labels,7)
            compare(style.fps,1)
            compare(style.labelSize,13)
            compare(style.background,"#050810")
            verify(!("vault" in style) && !("hover" in style))
        }
        function test_settings() {
            let component = Qt.createComponent("io.github.master_of_zen.cerebrum/contents/ui/config.qml")
            compare(component.status, Component.Ready, component.errorString())
            const config = createTemporaryObject(component, parent, {cfg_Vault:"~/Notes", cfg_Drift:true, cfg_Spatial:true, cfg_Motion:1, cfg_Fps: 20, cfg_Labels:14, cfg_NodeSize:100, cfg_LinkOpacity:23, cfg_Accent:"#89caff", cfg_Background:"#181b21"})
            verify(config !== null)
            const library = findChild(config, "library")
            tryCompare(library,"busy",false)
            compare(library.error,"")
            compare(library.choices.length,3)
            compare(library.choices[0],Styles.defaults(true))
            compare(library.current.motion,1)
            compare(library.current.labels,7)
            compare(config.cfg_Fps,20)
            verify(config.cfg_PulseLinks)
            config.cfg_PulseLinks = false
            library.select(library.choices[2])
            tryCompare(library.current,"name","Solar dust")
            compare(JSON.parse(config.cfg_SpaceStyle).name,"Solar dust")
            config.cfg_Spatial = false
            compare(library.choices[0],Styles.defaults(false))
            compare(library.current.name,"Obsidian")
            compare(library.current.minimal,true)
            compare(library.current.motion,1)
            library.change("motion",2)
            tryCompare(library.current,"motion",2)
            compare(Styles.desktop(config.values,false).motion,2)
            library.change("motion",1)
            compare(Styles.desktop(config.values,false).motion,1)
            library.change("fps",12)
            wait(30)
            compare(JSON.parse(config.cfg_FlatStyle).fps,12)
            compare(JSON.parse(config.cfg_SpaceStyle).fps,15)
            verify(!config.cfg_PulseLinks)
            verify(!("pulseLinks" in JSON.parse(config.cfg_FlatStyle)))
            compare(config.cfg_Vault,"~/Notes")
        }
    }
}
