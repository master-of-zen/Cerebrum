import QtQuick

Scene {
    required property var style
    property bool hideLabels: false
    spatial: style.spatial
    minimal: !spatial && style.minimal
    forces: style.forces
    coloring: style.coloring ?? ({})
    color: style.background
    nodeColor: style.node
    linkColor: style.link
    accent: style.accent
    nodeScale: style.size / 100
    linkOpacity: style.opacity / 100
    labelLimit: hideLabels ? 0 : style.labels
    labelsAtFit: style.labelsAtFit === true
    labelSize: style.labelSize
    motion: style.motion
    speed: style.speed / 100
    fps: style.fps
}
