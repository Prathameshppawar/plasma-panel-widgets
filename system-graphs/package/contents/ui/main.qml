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
    toolTipMainText: "System Graphs"
    toolTipSubText: tooltipText()
    toolTipTextFormat: Text.RichText

    function tooltipText() {
        const lines = [
            "CPU: " + history.cpu.formattedValue,
            "RAM used: " + history.ram.formattedValue
        ]
        if (typeof history.temp.value === "number") lines.push("Temperature: " + history.temp.formattedValue)
        lines.push("Download: " + history.down.formattedValue, "Upload: " + history.up.formattedValue)
        return lines.join("<br>")
    }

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
    }

    // Plasma 6.6 builds the panel view only when a popup view exists too: this is it. It draws only
    // while open (the History keeps recording either way).
    fullRepresentation: Item {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 34
        Layout.minimumHeight: Kirigami.Units.gridUnit * 20
        Layout.preferredWidth: Layout.minimumWidth
        Layout.preferredHeight: Layout.minimumHeight

        Graphs {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            readings: history
            active: root.expanded
            cpuColor: root.cpuColor
            ramColor: root.ramColor
            tempColor: root.tempColor
            downColor: root.downColor
            upColor: root.upColor
        }
    }
}
