pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C

C.Popup {
    id: help
    required property bool privateSession
    focus: true
    modal: true
    padding: 18
    width: Math.min(418, parent.width - 32)
    height: Math.min(body.implicitHeight + 2 * padding, parent.height - 24)
    background: Rectangle { color: "#171f2c"; border.color: "#39485c"; radius: 14 }

    component Copy: Text {
        color: "#c2cfe0"
        font.pixelSize: 13
        Layout.fillWidth: true
        wrapMode: Text.Wrap
    }
    contentItem: C.ScrollView {
        id: scroll
        clip: true
        contentWidth: availableWidth
        C.ScrollBar.horizontal.policy: C.ScrollBar.AlwaysOff
        ColumnLayout {
            id: body
            width: scroll.availableWidth - (scroll.contentHeight > scroll.availableHeight ? 12 : 0)
            spacing: 10
            RowLayout {
                Layout.fillWidth: true
                Copy {
                    text: qsTr("Controls and shortcuts")
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    color: "#edf2ff"
                }
                StudioButton {
                    glyph: "close"
                    quiet: true
                    hint: qsTr("Close  ·  Esc")
                    implicitHeight: 30
                    onClicked: help.close()
                }
            }
            Copy {
                text: qsTr("Drop a Markdown folder on the preview. Hover over a note to highlight its neighbors. Drag the background to pan in 2D or rotate in 3D. Scroll to zoom.")
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#354050" }
            Copy { text: qsTr("Click the preview to use the single-key shortcuts.") }
            Repeater {
                model: [
                    [qsTr("Open folder"), "Ctrl+O"],
                    [qsTr("Find a note by title or path"), "Ctrl+F"],
                    [qsTr("Save the current style as a preset"), "Ctrl+S"],
                    [qsTr("Switch between 2D and 3D"), "2 / 3"],
                    [qsTr("Pause or resume preview"), qsTr("Space")],
                    [qsTr("Zoom in or out"), "+ / −"],
                    [qsTr("Fit graph"), "R"],
                    [qsTr("Change motion"), "M"],
                    [qsTr("Appearance or node colors"), "P / G"],
                    [qsTr("Hide or restore preview names"), "L"],
                    [qsTr("Observatory and link activity"), "O"],
                    [qsTr("Enter or exit full screen"), qsTr("F11 / Esc")],
                    [qsTr("Show this guide"), "F1"]
                ]
                RowLayout {
                    required property var modelData
                    visible: !help.privateSession || !["L", "Ctrl+F"].includes(modelData[1])
                    Layout.fillWidth: true
                    Copy { text: parent.modelData[0]; color: "#edf2ff" }
                    Text { text: parent.modelData[1]; color: "#91ceff"; font.pixelSize: 13; font.weight: Font.DemiBold }
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#354050" }
            Copy {
                text: qsTr("Pause, zoom and camera changes affect only the preview. To hide titles on the wallpaper, set Max labels to 0 in Appearance and apply the wallpaper.")
            }
        }
    }
    onAboutToShow: {
        const view = scroll.contentItem as Flickable
        if (view) view.contentY = 0
    }
}
