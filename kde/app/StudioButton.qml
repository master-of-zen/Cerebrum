import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Layouts

C.Button {
    id: button
    property string glyph: ""
    property string hint: ""
    property bool caret: false
    property bool primary: false
    property bool selected: false
    property bool quiet: false
    property bool alignLeft: false
    property bool bordered: false
    property int glyphSize: 18
    property int textSize: 13
    property color foreground: primary ? "#0b1727" : selected ? "#a8d8ff" : "#e2e7f0"
    Accessible.name: text || hint
    hoverEnabled: true
    opacity: enabled ? 1 : .45
    horizontalPadding: !text ? 8 : 13
    verticalPadding: 0
    implicitHeight: 38
    implicitWidth: Math.max(34, content.implicitWidth + leftPadding + rightPadding)
    C.ToolTip.visible: hovered && hint !== ""
    C.ToolTip.delay: 550
    C.ToolTip.text: hint
    background: Rectangle {
        radius: 8
        color: button.primary ? (button.pressed ? "#70adf1" : button.hovered ? "#aad9ff" : "#91caff")
              : button.selected ? (button.hovered ? "#314a65" : "#293e56")
              : button.pressed ? "#354357" : button.hovered ? "#2c3545"
              : button.quiet ? "transparent" : "#202734"
        border.color: button.visualFocus ? "#a2d6ff" : button.bordered && !button.primary ? "#343d4e" : "transparent"
    }
    contentItem: RowLayout {
        id: content
        spacing: 8
        Glyph {
            visible: button.glyph !== ""
            name: button.glyph
            ink: button.primary || button.selected ? button.foreground : "#bdcadc"
            Layout.preferredWidth: button.glyphSize
            Layout.preferredHeight: button.glyphSize
            Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
        }
        Text {
            visible: button.text !== ""
            text: button.text
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            font.pixelSize: button.textSize
            font.weight: button.primary ? Font.DemiBold : Font.Medium
            color: button.foreground
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            horizontalAlignment: button.caret || button.alignLeft ? Text.AlignLeft : Text.AlignHCenter
        }
        Glyph {
            name: "down"
            ink: button.primary ? button.foreground : "#99a8bc"
            visible: button.caret
            Layout.preferredWidth: 15
            Layout.preferredHeight: 15
        }
    }
}
