// Panel view: a colour swatch and the value for CPU, RAM and temperature, no names. Download and upload
// share one swatch and sit on two small rows. It reads the same Sensor objects as History (readings), so
// there is only one set of them. Clicking is handled by main.qml (it opens the popup with the graphs).

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

MouseArea {
    id: root

    property var readings: null    // the widget's History
    property bool vertical: false  // in a vertical panel the entries are stacked
    property color cpuColor
    property color ramColor
    property color tempColor
    property color downColor

    readonly property real swatchWidth: Math.round(Kirigami.Units.smallSpacing * 1.25)
    readonly property real swatchHeight: Math.round(metrics.height * 0.8)
    // Not every machine reports a temperature; with none, its entry is left out.
    readonly property bool hasTemp: !!readings && typeof readings.temp.value === "number"
    // Room kept for a usual value, so the panel doesn't shift with every reading.
    readonly property var entries: !readings ? [] : [
        { sensor: readings.cpu, color: cpuColor, sample: "88.8%", shown: true },
        { sensor: readings.ram, color: ramColor, sample: "88.8 GiB", shown: true },
        { sensor: readings.temp, color: tempColor, sample: "88.8 °C", shown: hasTemp }
    ]

    // A fixed width in a horizontal panel; a vertical one gives the width and the entries fit into it.
    Layout.minimumWidth: vertical ? -1 : grid.implicitWidth
    Layout.preferredWidth: Layout.minimumWidth
    Layout.maximumWidth: vertical ? -1 : grid.implicitWidth
    Layout.minimumHeight: vertical ? grid.implicitHeight : -1
    Layout.preferredHeight: Layout.minimumHeight

    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor

    FontMetrics { id: metrics; font: Kirigami.Theme.defaultFont }
    TextMetrics { id: rateSample; font: Kirigami.Theme.smallFont; text: "888.8 KiB/s" }

    GridLayout {
        id: grid
        anchors.verticalCenter: parent.verticalCenter
        width: root.vertical ? root.width : implicitWidth
        columns: root.vertical ? 1 : 4
        columnSpacing: Kirigami.Units.largeSpacing
        rowSpacing: Kirigami.Units.smallSpacing

        Repeater {
            model: root.entries

            delegate: RowLayout {
                id: entry
                required property var modelData
                visible: modelData.shown
                Layout.fillWidth: root.vertical
                spacing: Kirigami.Units.smallSpacing

                TextMetrics { id: sample; font: Kirigami.Theme.defaultFont; text: entry.modelData.sample }

                Rectangle {
                    Layout.preferredWidth: root.swatchWidth
                    Layout.preferredHeight: root.swatchHeight
                    color: entry.modelData.color
                }
                PlasmaComponents.Label {
                    text: entry.modelData.sensor.formattedValue
                    Layout.minimumWidth: root.vertical ? 0 : Math.ceil(sample.advanceWidth)
                    Layout.fillWidth: root.vertical
                    horizontalAlignment: root.vertical ? Text.AlignHCenter : Text.AlignLeft
                    fontSizeMode: root.vertical ? Text.HorizontalFit : Text.FixedSize
                    minimumPixelSize: 8
                }
            }
        }

        RowLayout {
            Layout.fillWidth: root.vertical
            spacing: Kirigami.Units.smallSpacing

            Rectangle {
                Layout.preferredWidth: root.swatchWidth
                Layout.preferredHeight: rates.implicitHeight * 0.85
                color: root.downColor
            }
            ColumnLayout {
                id: rates
                Layout.fillWidth: root.vertical
                spacing: 0

                Repeater {
                    model: root.readings ? [
                        { arrow: "↓", sensor: root.readings.down },
                        { arrow: "↑", sensor: root.readings.up }
                    ] : []

                    delegate: RowLayout {
                        id: rate
                        required property var modelData
                        Layout.fillWidth: root.vertical
                        spacing: Kirigami.Units.smallSpacing

                        PlasmaComponents.Label {
                            text: rate.modelData.arrow
                            font: Kirigami.Theme.smallFont
                            opacity: 0.7
                        }
                        PlasmaComponents.Label {
                            text: rate.modelData.sensor.formattedValue
                            font: Kirigami.Theme.smallFont
                            Layout.minimumWidth: root.vertical ? 0 : Math.ceil(rateSample.advanceWidth)
                            Layout.fillWidth: root.vertical
                            fontSizeMode: root.vertical ? Text.HorizontalFit : Text.FixedSize
                            minimumPixelSize: 8
                        }
                    }
                }
            }
        }
    }
}
