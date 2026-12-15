import QtQuick
import QtQuick.Controls.Basic as C

C.TextField {
    id: field
    required property string hex
    signal committed(string color)
    readonly property bool valid: /^#?[0-9a-fA-F]{6}$/.test(text.trim())
    readonly property bool rejected: notice.running
    text: hex
    implicitHeight: 32
    selectByMouse: true
    color: "#e6edf7"
    font.pixelSize: 12
    leftPadding: 8
    Accessible.description: qsTr("Enter six hex digits, with or without #.")
    background: Rectangle {
        radius: 7
        color: "#101721"
        border.color: field.rejected || (field.activeFocus && !field.valid) ? "#ffacac"
            : field.activeFocus ? "#91ceff" : "#344256"
    }
    Timer { id: notice; interval: 2800 }
    C.ToolTip.visible: rejected && visible
    C.ToolTip.text: qsTr("Color unchanged. Use six hex digits, such as #89caff.")
    onTextEdited: notice.stop()
    onHexChanged: notice.stop()
    Keys.onEscapePressed: {
        notice.stop()
        text = Qt.binding(() => field.hex)
        selectAll()
    }
    onEditingFinished: {
        if (!valid) {
            notice.restart()
        } else {
            const next = "#" + text.trim().slice(-6).toLowerCase()
            if (next !== hex) committed(next)
        }
        text = Qt.binding(() => field.hex)
    }
}
