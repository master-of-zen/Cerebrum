import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import QtQuick.Dialogs
import org.kde.kirigami as Kirigami
import "Styles.js" as Styles

Kirigami.FormLayout {
    id: root
    // Plasma's Wallpaper settings page supplies these on construction.
    property var configDialog
    property var wallpaperConfiguration
    signal configurationChanged()
    property var parentLayout
    twinFormLayouts: parentLayout ? [parentLayout] : []
    property alias formLayout: root
    property alias cfg_Vault: path.text
    property alias cfg_Spatial: spatial.checked
    property alias cfg_Hover: hover.checked
    property alias cfg_PulseLinks: pulses.checked
    property string cfg_FlatStyle: ""
    property string cfg_SpaceStyle: ""

    // Keep the previous configuration readable until each view is edited.
    property int cfg_Motion: 0
    property bool cfg_Drift: true
    property int cfg_Fps: 20
    property int cfg_Labels: 14
    property int cfg_NodeSize: 100
    property int cfg_LinkOpacity: 23
    property color cfg_Background: "#181b21"
    property color cfg_Accent: "#89caff"
    readonly property var values: ({
        FlatStyle: cfg_FlatStyle, SpaceStyle: cfg_SpaceStyle,
        Motion: cfg_Motion, Drift: cfg_Drift, Fps: cfg_Fps, Labels: cfg_Labels,
        NodeSize: cfg_NodeSize, LinkOpacity: cfg_LinkOpacity,
        Background: cfg_Background, Accent: cfg_Accent
    })
    StyleLibrary {
        id: styles
        objectName: "library"
        spatial: spatial.checked
        onEdited: style => {
            if (style.spatial) root.cfg_SpaceStyle = JSON.stringify(style)
            else root.cfg_FlatStyle = JSON.stringify(style)
        }
    }
    function loadValues() {
        styles.flat = Styles.desktop(values,false)
        styles.space = Styles.desktop(values,true)
    }
    onValuesChanged: Qt.callLater(loadValues)
    Component.onCompleted: loadValues()

    RowLayout {
        Kirigami.FormData.label: qsTr("Vault folder")
        Controls.TextField {
            id: path
            Layout.preferredWidth: Kirigami.Units.gridUnit * 15
            placeholderText: qsTr("Empty uses the sample vault")
        }
        Controls.Button { text: qsTr("Browse…"); onClicked: folder.open() }
        FolderDialog {
            id: folder
            onAccepted: path.text = decodeURIComponent(selectedFolder.toString().replace(/^file:\/\//, ""))
        }
    }
    Controls.CheckBox { id: spatial; text: qsTr("3D constellation") }
    Controls.CheckBox { id: hover; text: qsTr("Highlight neighbors on hover") }
    Controls.CheckBox { id: pulses; checked: true; text: qsTr("Pulse new links") }
    StyleEditor {
        id: editor
        library: styles
        closable: false
        Layout.preferredWidth: 362
        Layout.preferredHeight: implicitHeight
        Kirigami.FormData.label: spatial.checked ? qsTr("3D style") : qsTr("2D style")
    }
}
