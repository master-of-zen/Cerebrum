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
    title: wallpaperSession.hasEdits() ? qsTr("Unapplied changes") : qsTr("Cerebrum")
    width: Math.min(1400, Math.max(minimumWidth, Screen.desktopAvailableWidth - 100))
    height: Math.min(914, Math.max(minimumHeight, Screen.desktopAvailableHeight - 100))
    minimumWidth: 852
    minimumHeight: 516
    visible: true
    color: "#171c25"
    property bool wasMaximized: false
    property bool discarding: false
    readonly property bool shortcutsAvailable: !desktop.busy && !confirmBox.visible && !pane.popupOpen
    onClosing: event => {
        if (discarding) return
        if (wallpaperSession.applying) {
            event.accepted = false
        } else if (wallpaperSession.hasEdits()) {
            event.accepted = false
            confirm("close")
        }
    }
    function confirm(action) {
        confirmBox.action = action
        confirmBox.open()
    }
    WallpaperSession {
        id: wallpaperSession
        objectName: "session"
        desktop: app.desktop
        useStartupVault: app.useStartupVault
        startupVault: app.startupVault
        onSwitched: {
            pane.finder.close()
            pane.graph.resetCamera(true)
            pane.graph.paused = false
            pane.graph.forceActiveFocus()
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
        id: studioHeader
        enabled: !app.desktop.busy
        session: wallpaperSession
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
            visible: wallpaperSession.problem !== ""
            color: "#33292a"
            RowLayout {
                id: message
                width: parent.width - 32
                anchors.centerIn: parent
                spacing: 12
                Glyph { name: "alert"; ink: "#ffbb94" }
                Text {
                    text: wallpaperSession.problem
                    textFormat: Text.PlainText
                    Layout.fillWidth: true
                    color: "#ffdcc5"
                    wrapMode: Text.Wrap
                    font.pixelSize: 13
                }
                StudioButton {
                    objectName: "refresh"
                    visible: !wallpaperSession.ready
                    text: qsTr("Reload desktop")
                    enabled: !app.desktop.busy
                    implicitHeight: 32
                    onClicked: studioHeader.reload()
                }
                StudioButton {
                    glyph: "close"
                    quiet: true
                    implicitHeight: 32
                    hint: qsTr("Dismiss")
                    onClicked: wallpaperSession.problem = ""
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
                session: wallpaperSession
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 380
                enabled: !app.desktop.busy
                legend: editor.visible && editor.editingColors
                onOpenFolder: studioHeader.choose()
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
                            studioHeader.chooseVault(path)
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
            Rectangle { visible: !pane.expanded; implicitWidth: 1; Layout.fillHeight: true; color: "#303746" }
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
                    library: wallpaperSession.library
                    privatePreview: pane.graph.hideLabels
                    desktopHover: wallpaperSession.hover
                    noteCount: pane.graph.count
                    colorStats: pane.graph.colorStats
                    onTuningForces: pane.graph.holdScale = true
                    onFitRequested: pane.graph.resetCamera()
                }
                Rectangle { implicitHeight: 1; Layout.fillWidth: true; color: "#303746" }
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
                        checked: wallpaperSession.hover
                        onToggled: wallpaperSession.hover = checked
                        C.ToolTip.visible: hovered
                        C.ToolTip.delay: 450
                        C.ToolTip.text: qsTr("Highlight neighbors on hover on the wallpaper.")
                    }
                    StudioSwitch {
                        objectName: "linkPulses"
                        Layout.fillWidth: true
                        text: qsTr("Pulse new links")
                        checked: wallpaperSession.pulseLinks
                        onToggled: wallpaperSession.pulseLinks = checked
                    }
                }
            }
        }
    }
    C.Popup {
        id: confirmBox
        objectName: "confirmBox"
        property string action
        readonly property bool all: action === "all"
        readonly property bool quitting: action === "close"
        readonly property bool reloading: action === "reload"
        readonly property string editedDisplays: wallpaperSession.displays.filter((s, i) => wallpaperSession.changedAt(i))
            .map(s => qsTr("Display %1").arg(s.screen + 1)).join(", ")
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
                text: confirmBox.all ? qsTr("Apply to all displays?")
                    : confirmBox.quitting ? qsTr("Discard unapplied changes?") : qsTr("Reload desktop settings?")
                font.pixelSize: 19
                font.weight: Font.DemiBold
                color: "#edf2ff"
            }
            Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: confirmBox.all
                    ? qsTr("Replace the wallpaper and any unsaved preview edits on all %1 connected displays with this vault and both styles.").arg(wallpaperSession.displays.length)
                    : confirmBox.reloading
                        ? (confirmBox.editedDisplays
                            ? qsTr("You have edits on %1. You can keep them if each edited display is connected and its wallpaper settings are unchanged.").arg(confirmBox.editedDisplays)
                            : qsTr("Keep edits to preview your changes on the selected display after connecting to Plasma."))
                            + "\n\n" + qsTr("Reloading won’t apply a wallpaper.")
                        : qsTr("Closing will discard your preview changes.")
                            + (confirmBox.editedDisplays ? "\n" + confirmBox.editedDisplays : "")
                            + "\n\n" + qsTr("Saved presets and applied wallpapers will stay in place.")
                color: "#bfccde"
                font.pixelSize: 14
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                spacing: 8
                StudioButton {
                    id: cancelButton
                    objectName: "cancel"
                    text: confirmBox.quitting ? qsTr("Keep editing") : qsTr("Cancel")
                    primary: confirmBox.quitting
                    onClicked: confirmBox.close()
                }
                StudioButton {
                    objectName: "continueAction"
                    text: confirmBox.all ? qsTr("Apply to all")
                        : confirmBox.quitting ? qsTr("Discard and close") : qsTr("Discard edits")
                    primary: confirmBox.all
                    enabled: !app.desktop.busy && (!confirmBox.all || studioHeader.canApply)
                    onClicked: {
                        confirmBox.close()
                        if (confirmBox.all) wallpaperSession.apply(true)
                        else if (confirmBox.quitting) {
                            app.discarding = true
                            app.close()
                        }
                        else wallpaperSession.refresh()
                    }
                }
                StudioButton {
                    objectName: "keepEdits"
                    visible: confirmBox.reloading
                    text: qsTr("Keep edits")
                    primary: true
                    enabled: !app.desktop.busy
                    onClicked: { confirmBox.close(); wallpaperSession.refresh(true) }
                }
            }
        }
        onOpened: cancelButton.forceActiveFocus()
    }
    Shortcut { sequence: "F11"; enabled: app.shortcutsAvailable; onActivated: pane.expanded = !pane.expanded }
    Shortcut { sequence: "F1"; enabled: !app.desktop.busy && !confirmBox.visible; onActivated: pane.toggleHelp() }
    Shortcut {
        sequence: "Escape"
        enabled: (pane.expanded || pane.finder.visible) && !pane.popupOpen && !confirmBox.visible
        onActivated: {
            if (pane.finder.visible) pane.finder.close()
            else pane.expanded = false
        }
    }
    Shortcut {
        sequences: [StandardKey.Find]
        enabled: app.shortcutsAvailable && pane.finder.available
        onActivated: pane.finder.open()
    }
    Shortcut { sequences: [StandardKey.Open]; enabled: app.shortcutsAvailable && !pane.expanded; onActivated: studioHeader.choose() }
    Shortcut { sequences: [StandardKey.Save]; enabled: app.shortcutsAvailable && !pane.expanded; onActivated: editor.showSave() }
}
