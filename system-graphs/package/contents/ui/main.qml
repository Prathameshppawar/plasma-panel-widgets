import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // One colour per reading, the same in the panel and in the popup.
    readonly property color cpuColor: "#ffaa28"
    readonly property color ramColor: "#e93dae"
    readonly property color tempColor: "#aee93d"
    readonly property color downColor: "#a882ff"
    readonly property color upColor: "#2fb3a6"

    // Records the last 10 minutes from the moment the widget loads, so the graphs already have a past
    // when the popup is opened. The panel view reads the same sensors.
    History { id: history }

    preferredRepresentation: compactRepresentation
    // Plasma's own text tooltip stays away: pointing at the widget shows the graphs (below).
    toolTipMainText: ""
    toolTipSubText: ""

    compactRepresentation: Compact {
        readings: history
        vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
        cpuColor: root.cpuColor
        ramColor: root.ramColor
        tempColor: root.tempColor
        downColor: root.downColor
        // The press itself closes an open popup, so go by how it was before the press.
        property bool wasExpanded: false
        onPressed: wasExpanded = root.expanded
        onClicked: root.expanded = !wasExpanded

        // Pointing at the widget shows the graphs too. Unlike the clicked popup this never takes the
        // keyboard; interactive keeps it open while the pointer is on the graphs.
        PlasmaCore.ToolTipArea {
            anchors.fill: parent
            active: !root.expanded
            interactive: true
            timeout: -1
            location: Plasmoid.location
            mainItem: Loader {
                sourceComponent: root.fullRepresentation
                Layout.minimumWidth: implicitWidth
                Layout.minimumHeight: implicitHeight
            }
        }
    }

    // The same view for pointing at the widget and for clicking it. It draws only while it is on screen
    // (the History keeps recording either way). Plasma 6.6 builds the panel view only when this exists.
    fullRepresentation: Item {
        id: view
        implicitWidth: Kirigami.Units.gridUnit * 34
        implicitHeight: Kirigami.Units.gridUnit * 20
        Layout.minimumWidth: implicitWidth
        Layout.minimumHeight: implicitHeight
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight

        Graphs {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            readings: history
            active: view.Window.visibility !== Window.Hidden
            cpuColor: root.cpuColor
            ramColor: root.ramColor
            tempColor: root.tempColor
            downColor: root.downColor
            upColor: root.upColor
        }
    }
}
