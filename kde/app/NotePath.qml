import QtQuick
import QtQuick.Controls.Basic as C

// Filenames can contain markup, and a deep path must not push controls away.
Text {
    id: path
    visible: text !== ""
    textFormat: Text.PlainText
    font.pixelSize: 13
    color: "#edf2ff"
    elide: Text.ElideMiddle
    HoverHandler { id: hover }
    C.ToolTip {
        visible: path.visible && hover.hovered && path.truncated
        delay: 400
        width: Math.max(160, path.width)
        contentItem: Text {
            text: path.text
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: "white"
        }
        background: Rectangle { color: "#202c3c"; radius: 7 }
    }
}
