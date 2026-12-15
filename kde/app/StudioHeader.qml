pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as C
import QtQuick.Dialogs
import QtQuick.Layouts

Rectangle {
    id: header
    required property var session
    required property var preview
    readonly property bool compact: width < 1080
    readonly property bool multiple: session.displays.length > 1
    readonly property bool canApply: session.ready && preview.count > 0 && !preview.status
    signal confirmRequested(string action)
    implicitHeight: 70
    color: "#151922"
    function choose() {
        folder.currentFolder = session.desktop.folderUrl(session.vault)
        folder.open()
    }
    function reload() {
        if (session.hasEdits()) confirmRequested("reload")
        else session.refresh()
    }
    function chooseVault(path) {
        if (path === session.vault) preview.reload()
        else session.vault = path
        preview.paused = false
        preview.forceActiveFocus()
    }
    component Drop: C.Popup {
        y: parent.height + 8
        padding: 6
        modal: false
        focus: true
        margins: 10
        background: Rectangle { radius: 11; color: "#1b2230"; border.color: "#394559" }
    }
    component Option: StudioButton {
        Layout.fillWidth: true
        quiet: true
        alignLeft: true
        implicitHeight: 38
    }
    component Rule: Rectangle {
        Layout.fillWidth: true
        Layout.margins: 4
        color: "#354050"
        implicitHeight: 1
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: header.compact ? 14 : 22
        anchors.rightMargin: header.compact ? 14 : 22
        spacing: header.compact ? 8 : 12
        Image {
            source: "icons/cerebrum.svg"
            sourceSize: Qt.size(80, 80)
            Layout.preferredWidth: 36
            Layout.preferredHeight: 36
        }
        Text {
            visible: header.width >= 960
            text: qsTr("Cerebrum")
            font.pixelSize: 20
            font.weight: Font.DemiBold
            color: "#f1f4fb"
            font.letterSpacing: -.3
        }
        Rectangle {
            visible: header.width >= 960
            implicitWidth: 1; implicitHeight: 26; color: "#313844"
            Layout.leftMargin: header.compact ? 4 : 10
            Layout.rightMargin: 4
        }
        StudioButton {
            objectName: "openFolder"
            visible: !header.session.vault
            glyph: "folder"
            text: qsTr("Open folder…")
            hint: qsTr("Open a local Markdown folder  ·  Ctrl+O")
            bordered: true
            onClicked: header.choose()
        }
        StudioButton {
            id: vault
            objectName: "vaultMenu"
            text: header.session.vault ? header.session.desktop.displayPath(header.session.vault) : qsTr("Sample vault")
            hint: vaultMenu.visible ? "" : header.session.vault || qsTr("Choose a Markdown folder")
            glyph: header.session.vault ? "folder" : "graph"
            caret: true
            bordered: true
            Layout.maximumWidth: Math.max(126, header.width * .26)
            Layout.minimumWidth: 108
            Layout.preferredWidth: Math.max(146, implicitWidth)
            onClicked: vaultMenu.open()
            Drop {
                id: vaultMenu
                width: Math.max(238, vault.width)
                contentItem: ColumnLayout {
                    spacing: 2
                    Option {
                        objectName: "browseVault"
                        glyph: "folder"; text: qsTr("Choose folder…")
                        onClicked: { vaultMenu.close(); header.choose() }
                    }
                    Option {
                        objectName: "useSample"
                        glyph: "graph"; text: qsTr("Use sample vault")
                        onClicked: { vaultMenu.close(); header.chooseVault("") }
                    }
                    Rule {}
                    Option {
                        objectName: "reloadVault"
                        glyph: "reload"; text: qsTr("Reload vault")
                        onClicked: { vaultMenu.close(); header.preview.reload() }
                    }
                }
            }
        }
        Item { Layout.fillWidth: true }
        StudioButton {
            id: revert
            objectName: "revertDraft"
            glyph: "reload"
            text: header.compact ? "" : qsTr("Revert")
            hint: qsTr("Restore the settings for this display")
            visible: header.session.edited
            quiet: true
            onClicked: header.session.reset()
        }
        StudioButton {
            id: target
            objectName: "displayMenu"
            glyph: "monitor"
            caret: true
            bordered: true
            text: header.compact && header.session.display
                  ? qsTr("Display %1").arg(header.session.index + 1) : header.session.label(header.session.display)
            hint: outputMenu.visible ? "" : header.session.display?.pixels ?? qsTr("Reconnect to Plasma")
            Layout.maximumWidth: header.compact ? 161 : 248
            onClicked: outputMenu.open()
            Drop {
                id: outputMenu
                objectName: "displayOptions"
                width: 344
                x: target.width - width
                contentItem: ColumnLayout {
                    spacing: 2
                    Repeater {
                        model: header.session.displays
                        Option {
                            required property var modelData
                            required property int index
                            objectName: "selectDisplay" + index
                            selected: header.session.index === index
                            glyph: selected ? "check" : "monitor"
                            text: header.session.label(modelData) + (modelData.pixels ? "   " + modelData.pixels : "")
                                + (header.session.changedAt(index) ? qsTr("  ·  Edited") : "")
                            onClicked: { outputMenu.close(); header.session.select(index) }
                        }
                    }
                    Rule { visible: header.session.displays.length > 0 }
                    Option {
                        objectName: "reloadDisplays"
                        glyph: "reload"; text: qsTr("Reload desktop settings")
                        onClicked: { outputMenu.close(); header.reload() }
                    }
                }
            }
        }
        RowLayout {
            spacing: 4
            StudioButton {
                objectName: "applyWallpaper"
                text: header.session.applying ? qsTr("Applying…")
                    : header.session.current ? qsTr("Applied") : qsTr("Apply wallpaper")
                glyph: "check"
                primary: true
                enabled: header.canApply && !header.session.current
                hint: qsTr("Apply to %1").arg(header.session.label(header.session.display))
                onClicked: header.session.apply(false)
            }
            StudioButton {
                objectName: "moreTargets"
                visible: header.multiple
                enabled: header.canApply
                glyph: "down"
                hint: qsTr("More display options")
                primary: true
                onClicked: more.open()
                Drop {
                    id: more
                    x: parent.width - width
                    width: 256
                    contentItem: ColumnLayout {
                        Option {
                            objectName: "applyAll"
                            glyph: "copy"
                            text: qsTr("Apply to all %1 displays…").arg(header.session.displays.length)
                            onClicked: { more.close(); header.confirmRequested("all") }
                        }
                    }
                }
            }
        }
    }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#303746" }
    FolderDialog {
        id: folder
        title: qsTr("Choose your Markdown vault")
        onAccepted: {
            const path = header.session.desktop.folder(selectedFolder)
            if (path) header.chooseVault(path)
            else header.session.problem = qsTr("Choose a folder on this computer.")
        }
    }
}
