import QtQuick
import QtQuick.Shapes

Item {
    id: icon
    property string name
    property color ink: "#c4ccdc"
    implicitWidth: 18
    implicitHeight: 18
    readonly property string path: ({
        "folder":"M3 6 Q3 4 5 4 H10 L12.5 7 H19 Q21 7 21 9 V18 Q21 20 19 20 H5 Q3 20 3 18 Z M3 10 H21",
        "monitor":"M4 4 H20 Q22 4 22 6 V15 Q22 17 20 17 H4 Q2 17 2 15 V6 Q2 4 4 4 M12 17 V21 M8 21 H16",
        "down":"M6 9 L12 15 18 9",
        "up":"M6 15 L12 9 18 15",
        "find":"M10 3 a7 7 0 1 1 -.01 0 M15 15 L21 21",
        "check":"M4 12 9 17 20 6",
        "graph":"M5 14 L10 7 M14 6 L19 12 M8 17 L16 16 M12 2 a3 3 0 1 1 -.01 0 M5 14 a3 3 0 1 1 -.01 0 M19 12 a3 3 0 1 1 -.01 0",
        "cube":"M12 2 21 7 21 17 12 22 3 17 3 7 12 2 M3 7 12 12 21 7 M12 12 V22",
        "play":"M7 4 20 12 7 20 Z",
        "pause":"M8 5 V19 M16 5 V19",
        "minus":"M5 12 H19",
        "plus":"M5 12 H19 M12 5 V19",
        "fit":"M3 9 V4 H8 M16 4 H21 V9 M21 15 V20 H16 M8 20 H3 V15 M12 8.5 a3.5 3.5 0 1 1 -.01 0",
        "expand":"M14 4 H20 V10 M20 4 L14 10 M4 14 V20 H10 M4 20 L10 14",
        "restore":"M20 10 H14 V4 M14 10 L20 4 M10 20 V14 H4 M10 14 L4 20",
        "pulse":"M2 12 H6 L10 4 14 20 18 12 H22",
        "reload":"M4 10 A8.2 8.2 0 1 1 5.5 17 M4 4 V10 H10",
        "close":"M6 6 L18 18 M6 18 L18 6",
        "alert":"M12 3 a9 9 0 1 1 -.01 0 M12 7 V13 M12 16 v.3",
        "help":"M12 3 a9 9 0 1 1 -.01 0 M9.3 9 A2.7 2.7 0 1 1 13.2 11.4 Q12 12 12 13.5 M12 16.5 v.2",
        "eye":"M2 12 Q6 4 12 4.5 Q18 4 22 12 Q18 20 12 19.5 Q6 20 2 12 M12 8.8 a3.2 3.2 0 1 1 -.01 0",
        "eyeOff":"M3 3 L21 21 M5 8 Q3 10 2 12 Q6 21 15 19 M9 5 Q17 3 22 12 L19 16 M9 10 A3.6 3.6 0 0 0 14 15",
        "copy":"M9 10 Q9 8 11 8 H19 Q21 8 21 10 V19 Q21 21 19 21 H11 Q9 21 9 19 Z M5 16 Q3 16 3 14 V5 Q3 3 5 3 H13 Q15 3 15 5"
    })[name] ?? ""
    Shape {
        visible: icon.path !== ""
        width: 24; height: 24
        transformOrigin: Item.TopLeft
        scale: Math.min(icon.width, icon.height) / 24
        ShapePath {
            strokeWidth: icon.name === "pause" ? 3.1 : 1.75
            strokeColor: icon.ink
            fillColor: icon.name === "play" ? icon.ink : "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: icon.path }
        }
    }
}
