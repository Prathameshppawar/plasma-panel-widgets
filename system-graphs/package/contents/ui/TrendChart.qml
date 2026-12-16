// One small graph: a heading with the reading, and its line over the recorded time.

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents
import org.kde.ksysguard.formatter as Formatter

ColumnLayout {
    id: root

    property var readings: null   // the widget's History
    property bool active: true    // false while the popup is closed
    property string title
    property var series: []       // [{ key, color, prefix }]
    property real maximum: 0      // top of the scale; 0 picks a round one from the data
    property var shown: null      // the sample whose values the heading shows
    property double markedTime: 0 // where the crosshair stands; 0 for none
    property real gutter: 0       // room for the scale's labels, equal in all graphs so they line up

    signal hovered(real msAgo)    // -1 when the pointer leaves

    readonly property var unit: series.length && readings ? readings.units[series[0].key] : 0
    readonly property real peak: {
        if (!active || !readings) return 0
        readings.revision
        let top = 0
        for (const s of readings.samples) for (const line of series) top = Math.max(top, s[line.key] ?? 0)
        return top
    }
    readonly property real scaleTop: maximum > 0 ? maximum : roundTop(peak)

    function format(value) { return value === null || value === undefined ? "–" : Formatter.Formatter.formatValueShowNull(value, unit) }
    // 1, 2, 5, 10, … in the value's own unit (KiB/s, MiB/s); never below 100 KiB/s, so idle traffic looks idle.
    function roundTop(value) {
        value = Math.max(value, 100 * 1024)
        const scale = Math.pow(1024, Math.floor(Math.log(value) / Math.log(1024)))
        for (const step of [1, 2, 5, 10, 20, 50, 100, 200, 500]) if (value <= step * scale) return step * scale
        return 1024 * scale
    }

    spacing: Kirigami.Units.smallSpacing

    RowLayout {
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        PlasmaComponents.Label { text: root.title; opacity: 0.75; Layout.rightMargin: Kirigami.Units.smallSpacing }
        Repeater {
            model: root.series
            delegate: RowLayout {
                id: reading
                required property var modelData
                spacing: Kirigami.Units.smallSpacing
                Layout.rightMargin: Kirigami.Units.smallSpacing
                Rectangle {
                    Layout.preferredWidth: Math.round(Kirigami.Units.smallSpacing * 1.25)
                    Layout.preferredHeight: Math.round(value.implicitHeight * 0.7)
                    color: reading.modelData.color
                }
                PlasmaComponents.Label {
                    id: value
                    text: (reading.modelData.prefix ?? "") + root.format(root.shown ? root.shown[reading.modelData.key] : null)
                    font.bold: true
                }
            }
        }
        Item { Layout.fillWidth: true }
        PlasmaComponents.Label {
            visible: root.series.length === 1
            text: "peak " + root.format(root.peak)
            font: Kirigami.Theme.smallFont
            opacity: 0.75
        }
    }

    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true

        Repeater {
            model: [1, 0.5, 0]
            delegate: Item {
                id: line
                required property real modelData
                width: parent.width
                y: plot.y + Math.round(plot.height * (1 - modelData))
                Rectangle { x: root.gutter; width: parent.width - x; height: 1; color: Kirigami.Theme.textColor; opacity: line.modelData === 0 ? 0.3 : 0.12 }
                PlasmaComponents.Label {
                    visible: line.modelData > 0
                    width: root.gutter - Kirigami.Units.smallSpacing
                    anchors.verticalCenter: parent.top
                    horizontalAlignment: Text.AlignRight
                    text: root.format(root.scaleTop * line.modelData).replace(/[.,]0(?=\D)/, "")
                    font: Kirigami.Theme.smallFont
                    opacity: 0.6
                }
            }
        }

        Canvas {
            id: plot
            anchors { fill: parent; leftMargin: root.gutter; topMargin: Math.round(Kirigami.Theme.smallFont.pixelSize > 0 ? Kirigami.Theme.smallFont.pixelSize / 2 : 6); bottomMargin: 1 }

            function xOf(t) { return width - (root.readings.now - t) / root.readings.spanMs * width }
            function yOf(v) { return height - Math.max(0, Math.min(1, v / root.scaleTop)) * (height - 1) }

            // Unbroken runs of readings: a gap (laptop asleep, sensor silent) stays a gap.
            function runsOf(key) {
                const runs = []
                let run = null, last = 0
                for (const s of root.readings.samples) {
                    if (s[key] === null) { run = null; continue }
                    if (!run || s.t - last > root.readings.stepMs * 4) runs.push(run = [])
                    run.push(s)
                    last = s.t
                }
                return runs
            }

            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                if (!root.active || root.scaleTop <= 0) return
                for (const line of root.series) {
                    for (const run of runsOf(line.key)) {
                        const trace = () => { ctx.beginPath(); run.forEach((s, i) => i ? ctx.lineTo(xOf(s.t), yOf(s[line.key])) : ctx.moveTo(xOf(s.t), yOf(s[line.key]))) }
                        trace()
                        ctx.lineTo(xOf(run[run.length - 1].t), height)
                        ctx.lineTo(xOf(run[0].t), height)
                        ctx.closePath()
                        ctx.fillStyle = Qt.alpha(line.color, 0.15)
                        ctx.fill()
                        trace()
                        ctx.strokeStyle = line.color
                        ctx.lineWidth = 1.5
                        ctx.lineJoin = "round"
                        ctx.stroke()
                    }
                }
                if (root.markedTime > 0 && root.shown) {
                    const x = xOf(root.shown.t)
                    ctx.fillStyle = Qt.alpha(Kirigami.Theme.textColor, 0.5)
                    ctx.fillRect(Math.round(x), 0, 1, height)
                    for (const line of root.series) {
                        if (root.shown[line.key] === null) continue
                        // A ring in the background colour keeps the dot clear of its own line.
                        for (const [radius, color] of [[5.5, Kirigami.Theme.backgroundColor], [3.5, line.color]]) {
                            ctx.beginPath()
                            ctx.arc(x, yOf(root.shown[line.key]), radius, 0, 2 * Math.PI)
                            ctx.fillStyle = color
                            ctx.fill()
                        }
                    }
                }
            }
            // Nothing is painted while the popup is closed; opening it paints once with the latest data.
            function repaint() { if (root.active) requestPaint() }
            onWidthChanged: repaint()
            onHeightChanged: repaint()
            onVisibleChanged: repaint()
            Connections { target: root.readings; function onRevisionChanged() { plot.repaint() } }
            Connections {
                target: root
                function onActiveChanged() { plot.repaint() }
                function onShownChanged() { plot.repaint() }
                function onMarkedTimeChanged() { plot.repaint() }
                function onSeriesChanged() { plot.repaint() }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                onPositionChanged: mouse => root.hovered((1 - mouse.x / width) * root.readings.spanMs)
                onExited: root.hovered(-1)
            }
        }
    }
}
