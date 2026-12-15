import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Basic as C
import QtQuick.Window
import "io.github.master_of_zen.cerebrum/contents/ui"

C.ApplicationWindow {
    id: app
    required property var desktop
    property bool useStartupVault: false
    property string startupVault: ""
    readonly property int sidebarWidth: Math.round(Math.min(408, Math.max(356, width * .30)))
    title: qsTr("Cerebrum")
    width: Math.min(1400, Math.max(minimumWidth, Screen.desktopAvailableWidth - 100))
    height: Math.min(914, Math.max(minimumHeight, Screen.desktopAvailableHeight - 100))
    minimumWidth: 852
    minimumHeight: 516
    visible: true
    color: "#171c25"
    property bool wasMaximized: false
    function confirm(action) {
        confirmBox.action = action
        confirmBox.open()
    }
    WallpaperSession {
        id: session
        objectName: "session"
        desktop: app.desktop
        useStartupVault: app.useStartupVault
        startupVault: app.startupVault
        onSwitched: {
            pane.graph.resetCamera(true)
            pane.graph.paused = false
            editor.confirm = ""
            editor.naming = false
        }
        onApplied: amount => {
            toast.text = amount === 1 ? qsTr("Wallpaper applied to display %1").arg(index + 1)
                                      : qsTr("Wallpaper applied to %1 displays").arg(amount)
            notification.restart()
        }
    }
    header: StudioHeader {
        id: top
        enabled: !app.desktop.busy
        session: session
        preview: pane.graph
        visible: !pane.expanded
        onConfirmRequested: action => app.confirm(action)
    }
    ColumnLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: message.implicitHeight + 14
            visible: session.problem !== ""
            color: "#33292a"
            RowLayout {
                id: message
                width: parent.width - 32
                anchors.centerIn: parent
                spacing: 12
                Glyph { name: "alert"; ink: "#ffbb94" }
                Text {
                    text: session.problem
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    color: "#ffdcc5"
                    wrapMode: Text.Wrap
                    font.pixelSize: 13
                }
                StudioButton {
                    objectName: "refresh"
                    text: qsTr("Reload desktop")
                    enabled: !app.desktop.busy
                    implicitHeight: 32
                    onClicked: top.reload()
                }
                StudioButton {
                    glyph: "close"
                    quiet: true
                    implicitHeight: 32
                    hint: qsTr("Dismiss")
                    onClicked: session.problem = ""
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0
            PreviewPane {
                id: pane
                objectName: "previewPane"
                session: session
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 380
                enabled: !app.desktop.busy
                legend: editor.visible && editor.editingColors
                onOpenFolder: top.choose()
                onShowSection: name => {
                    if (expanded) expanded = false
                    editor.section = name
                }
                onExpandedChanged: {
                    if (expanded) {
                        app.wasMaximized = app.visibility === Window.Maximized
                        app.showFullScreen()
                    } else if (app.wasMaximized) app.showMaximized()
                    else app.showNormal()
                }
                DropArea {
                    id: drop
                    anchors.fill: parent
                    enabled: !pane.expanded
                    onEntered: drag => drag.accepted = drag.hasUrls && drag.urls.length === 1
                                                       && !!app.desktop.folder(drag.urls[0])
                    onDropped: event => {
                        const path = app.desktop.folder(event.urls[0])
                        if (path) {
                            top.chooseVault(path)
                            event.accept(Qt.CopyAction)
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: drop.containsDrag
                        color: "#dd161e2e"
                        border.width: 2
                        border.color: "#91caff"
                        Text { anchors.centerIn: parent; text: qsTr("Drop a vault folder here"); color: "white"; font.pixelSize: 20 }
                    }
                }
                Rectangle {
                    anchors.top: parent.top
                    anchors.topMargin: 72
                    anchors.horizontalCenter: parent.horizontalCenter
                    color: "#172e2a"
                    border.color: "#315f51"
                    height: 44
                    width: toast.implicitWidth + 40
                    radius: 10
                    visible: notification.running
                    Timer { id: notification; interval: 3500 }
                    Text { id: toast; color: "#9de6ca"; anchors.centerIn: parent; font.pixelSize: 14 }
                }
            }
            Rectangle { visible: !pane.expanded; width: 1; Layout.fillHeight: true; color: "#303746" }
            ColumnLayout {
                objectName: "sidebar"
                enabled: !app.desktop.busy
                visible: !pane.expanded
                spacing: 0
                Layout.preferredWidth: app.sidebarWidth
                Layout.minimumWidth: app.sidebarWidth
                Layout.maximumWidth: app.sidebarWidth
                Layout.fillHeight: true
                StyleEditor {
                    id: editor
                    objectName: "styleEditor"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 0
                    embedded: true
                    closable: false
                    library: session.library
                    privatePreview: pane.graph.hideLabels
                    noteCount: pane.graph.count
                    colorStats: pane.graph.colorStats
                    onTuningForces: pane.graph.holdScale = true
                    onFitRequested: pane.graph.resetCamera()
                }
                Rectangle { height: 1; Layout.fillWidth: true; color: "#303746" }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 20
                    Layout.rightMargin: 20
                    Layout.topMargin: 15
                    Layout.bottomMargin: 15
                    spacing: 24
                    StudioSwitch {
                        objectName: "desktopHover"
                        Layout.fillWidth: true
                        text: qsTr("Desktop hover")
                        checked: session.hover
                        onToggled: session.hover = checked
                        C.ToolTip.visible: hovered
                        C.ToolTip.delay: 450
                        C.ToolTip.text: qsTr("Highlight neighbors on hover on the wallpaper.")
                    }
                    StudioSwitch {
                        objectName: "linkPulses"
                        Layout.fillWidth: true
                        text: qsTr("Pulse new links")
                        checked: session.pulseLinks
                        onToggled: session.pulseLinks = checked
                    }
                }
            }
        }
    }
    C.Popup {
        id: confirmBox
        property string action
        readonly property bool all: action === "all"
        modal: true
        focus: true
        anchors.centerIn: parent
        width: 418
        padding: 24
        background: Rectangle { color: "#1a222f"; border.color: "#3a495e"; radius: 14 }
        contentItem: ColumnLayout {
            spacing: 16
            Text {
                Layout.fillWidth: true
                text: confirmBox.all ? qsTr("Apply to all displays?") : qsTr("Reload desktop settings?")
                font.pixelSize: 19
                font.weight: Font.DemiBold
                color: "#edf2ff"
            }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: confirmBox.all
                    ? qsTr("Replace the wallpaper and any unsaved preview edits on all %1 connected displays with this vault and both styles.").arg(session.displays.length)
                    : qsTr("This will discard unsaved changes in the preview for all displays. Your saved presets will stay in the library.")
                color: "#bfccde"
                font.pixelSize: 14
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                StudioButton { objectName: "cancel"; text: qsTr("Cancel"); onClicked: confirmBox.close() }
                StudioButton {
                    objectName: "continueAction"
                    text: confirmBox.all ? qsTr("Apply to all") : qsTr("Reload")
                    primary: true
                    onClicked: {
                        confirmBox.close()
                        if (confirmBox.all) session.apply(true)
                        else session.refresh()
                    }
                }
            }
        }
    }
    Shortcut { sequence: "F11"; onActivated: pane.expanded = !pane.expanded }
    Shortcut { sequence: "Escape"; enabled: pane.expanded; onActivated: pane.expanded = false }
    Shortcut { sequence: StandardKey.Open; enabled: !desktop.busy && !pane.expanded; onActivated: top.choose() }
    Shortcut { sequence: StandardKey.Save; enabled: !desktop.busy && !pane.expanded; onActivated: editor.showSave() }
}
