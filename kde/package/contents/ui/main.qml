import QtQuick
import org.kde.plasma.plasmoid
import "Styles.js" as Styles

WallpaperItem {
    id: wallpaper
    // Plasma reports panel-free coordinates relative to this containment.
    // Small settings thumbnails can have a different size or no containment.
    readonly property rect workArea: {
        const area = wallpaper.parent?.plasmoid?.availableScreenRect
        if (!scene.spatial && area && area.width > 0 && area.height > 0
                && area.x >= 0 && area.y >= 0 && area.x + area.width <= width
                && area.y + area.height <= height)
            return area
        return Qt.rect(0,0,width,height)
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
        vault: wallpaper.configuration.Vault
        interactive: wallpaper.configuration.Hover
        pulseLinks: wallpaper.configuration.PulseLinks
        style: Styles.desktop(wallpaper.configuration, wallpaper.configuration.Spatial)
    }
}
