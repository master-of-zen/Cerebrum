import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts

C.Switch {
    id: control
    padding: 0
    spacing: 10
    implicitHeight: 30
    hoverEnabled: true
    contentItem: Text {
        text: control.text
        font.pixelSize: 13
        verticalAlignment: Text.AlignVCenter
        rightPadding: control.indicator.width + control.spacing
        color: control.hovered ? "white" : "#dbe2ed"
        elide: Text.ElideRight
    }
    indicator: Rectangle {
        implicitWidth: 36
        implicitHeight: 20
        x: control.width - width
        anchors.verticalCenter: parent.verticalCenter
        radius: 10
        color: control.checked ? "#91caff" : "#414b5c"
        border.color: control.visualFocus ? "white" : "transparent"
        Rectangle {
            width: 14; height: 14; radius: 7; y: 3
            x: control.checked ? 19 : 3
            color: control.checked ? "#11243a" : "#dce3ee"
            Behavior on x { NumberAnimation { duration: 115; easing.type: Easing.OutCubic } }
        }
    }
}
