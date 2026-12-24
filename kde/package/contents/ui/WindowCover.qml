import QtQuick
import org.kde.taskmanager as TaskManager

// Whether a maximized or fullscreen window hides the desktop on one display.
// Plasma alone may list windows on Wayland. Elsewhere this stays false.
Item {
    id: cover
    property rect screenGeometry
    property bool covered: false
    visible: false

    function check() {
        const role = TaskManager.AbstractTasksModel
        let found = false
        for (let i = 0; i < windows.count && !found; ++i) {
            const row = windows.index(i, 0)
            found = !windows.data(row, role.IsMinimized)
                    && (windows.data(row, role.IsMaximized) || windows.data(row, role.IsFullScreen))
        }
        covered = found && screenGeometry.width > 0
    }
    onScreenGeometryChanged: Qt.callLater(check)

    TaskManager.VirtualDesktopInfo { id: desktops }
    TaskManager.ActivityInfo { id: activities }
    TaskManager.TasksModel {
        id: windows
        groupMode: TaskManager.TasksModel.GroupDisabled
        sortMode: TaskManager.TasksModel.SortDisabled
        screenGeometry: cover.screenGeometry
        virtualDesktop: desktops.currentDesktop
        activity: activities.currentActivity
        filterByScreen: true
        filterByVirtualDesktop: true
        filterByActivity: true
        onCountChanged: Qt.callLater(cover.check)
        onDataChanged: Qt.callLater(cover.check)
        onModelReset: Qt.callLater(cover.check)
        onRowsInserted: Qt.callLater(cover.check)
        onRowsRemoved: Qt.callLater(cover.check)
    }
}
