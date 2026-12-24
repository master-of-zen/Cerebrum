import QtQuick
import org.kde.kwindowsystem
import org.kde.plasma.plasmoid
import "Styles.js" as Styles

WallpaperItem {
    id: wallpaper
    // The host and the keys from main.xml are supplied dynamically by Plasma.
    readonly property var host: parent
    readonly property var settings: configuration
    // Plasma reports panel-free coordinates relative to this containment.
    // Small settings thumbnails can have a different size or no containment.
    readonly property rect workArea: {
        const area = wallpaper.host?.plasmoid?.availableScreenRect
        if (area && area.width > 0 && area.height > 0
                && area.x >= 0 && area.y >= 0 && area.x + area.width <= width
                && area.y + area.height <= height)
            return area
        return Qt.rect(0,0,width,height)
    }
    WindowCover {
        id: cover
        screenGeometry: wallpaper.host?.plasmoid?.screenGeometry ?? Qt.rect(0,0,0,0)
    }
    Rectangle {
        anchors.fill: parent
        color: scene.color
        visible: scene.width < width || scene.height < height
    }
    StyledScene {
        id: scene
        x: wallpaper.workArea.x
        y: wallpaper.workArea.y
        width: wallpaper.workArea.width
        height: wallpaper.workArea.height
        // Keep notes out from under panels while the sky still fills the screen.
        clip: !spatial
        skySize: Qt.size(wallpaper.width, wallpaper.height)
        skyOrigin: Qt.point(-x, -y)
        vault: wallpaper.settings.Vault
        interactive: wallpaper.settings.Hover
        paused: cover.covered && !KWindowSystem.showingDesktop
        pulseLinks: wallpaper.settings.PulseLinks
        autoRestart: true
        style: Styles.desktop(wallpaper.settings, wallpaper.settings.Spatial)
    }
}
