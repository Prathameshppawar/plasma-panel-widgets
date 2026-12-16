// The popup: CPU, RAM, temperature and network over the last 10 minutes. Pointing at any graph
// marks the same moment in all four and shows the readings from then.

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

ColumnLayout {
    id: root

    property var readings: null   // the widget's History
    property bool active: true    // false while the popup is closed: nothing is worked out or painted then
    property color cpuColor: "#ffaa28"
    property color ramColor: "#e93dae"
    property color tempColor: "#aee93d"
    property color downColor: "#a882ff"
    property color upColor: "#2fb3a6"

    property real msAgo: -1
    readonly property var shown: {
        if (!active || !readings) return null
        readings.revision
        const all = readings.samples
        if (!all.length) return null
        if (msAgo < 0) return all[all.length - 1]
        const at = readings.now - msAgo
        return all.reduce((best, s) => Math.abs(s.t - at) < Math.abs(best.t - at) ? s : best)
    }
    readonly property double markedTime: msAgo >= 0 && shown ? shown.t : 0

    function agoText(ms) {
        const seconds = Math.round(ms / 1000)
        if (seconds < 2) return "Now"
        if (seconds < 60) return seconds + " s ago"
        return Math.floor(seconds / 60) + " min " + (seconds % 60) + " s ago"
    }

    spacing: Kirigami.Units.largeSpacing

    TextMetrics { id: scaleMetrics; font: Kirigami.Theme.smallFont; text: "500 KiB/s" }

    PlasmaComponents.Label {
        text: root.markedTime > 0
            ? root.agoText(root.readings.now - root.markedTime) + " · " + new Date(root.markedTime).toLocaleTimeString(Qt.locale(), "h:mm:ss AP")
            : "Last 10 minutes"
        font.bold: true
    }

    GridLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        columns: 2
        columnSpacing: Kirigami.Units.gridUnit
        rowSpacing: Kirigami.Units.gridUnit
        uniformCellWidths: true
        uniformCellHeights: true

        Repeater {
            model: [
                { title: "CPU", maximum: 100, series: [{ key: "cpu", color: root.cpuColor }] },
                { title: "RAM", maximum: root.readings ? root.readings.ramTotal : 0, series: [{ key: "ram", color: root.ramColor }] },
                { title: "Temp", maximum: 100, series: [{ key: "temp", color: root.tempColor }] },
                { title: "Network", maximum: 0, series: [{ key: "down", color: root.downColor, prefix: "↓ " }, { key: "up", color: root.upColor, prefix: "↑ " }] }
            ]
            delegate: TrendChart {
                required property var modelData
                Layout.fillWidth: true
                Layout.fillHeight: true
                readings: root.readings
                active: root.active
                title: modelData.title
                maximum: modelData.maximum
                series: modelData.series
                gutter: Math.ceil(scaleMetrics.advanceWidth) + Kirigami.Units.smallSpacing
                shown: root.shown
                markedTime: root.markedTime
                onHovered: msAgo => root.msAgo = msAgo
            }
        }
    }
}
