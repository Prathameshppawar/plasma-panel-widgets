import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // From contents/code/docker_status.py: [{ name, image, status, project, memBytes }]
    property var running: []
    readonly property bool active: running.length > 0
    readonly property string scriptPath: decodeURIComponent(Qt.resolvedUrl("../code/docker_status.py").toString().replace(/^file:\/\//, ""))
    readonly property string command: "python3 -I '" + scriptPath + "'"

    preferredRepresentation: compactRepresentation
    // Plasma 6.6 builds the panel view only when a popup view exists too. Clicking opens it: the container list.
    fullRepresentation: PlasmaComponents.Label {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 22
        padding: Kirigami.Units.largeSpacing
        text: root.active ? "<b>" + root.toolTipMainText + "</b><br><br>" + root.detailsText() : "No containers running"
        textFormat: Text.RichText
        wrapMode: Text.WordWrap
    }
    toolTipMainText: running.length + (running.length === 1 ? " container" : " containers") + " running"
    toolTipSubText: detailsText()
    toolTipTextFormat: Text.RichText

    function sizeText(bytes) {
        if (bytes >= 1024 ** 3) return (bytes / 1024 ** 3).toFixed(1) + " GiB"
        return Math.round(bytes / 1024 ** 2) + " MiB"
    }
    function htmlEscape(text) { return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function detailsText() {
        if (!active) return ""
        const groups = {}
        let total = 0
        for (const c of running) {
            const group = c.project || "Other containers"
            if (!groups[group]) groups[group] = []
            groups[group].push(htmlEscape(c.name) + " · " + htmlEscape(c.status) + (c.memBytes ? " · " + sizeText(c.memBytes) : ""))
            total += c.memBytes || 0
        }
        const sections = Object.keys(groups).sort().map(g => "<b>" + htmlEscape(g) + "</b><br>" + groups[g].join("<br>"))
        if (total > 0) sections.push("<i>Using " + sizeText(total) + " of RAM in all</i>")
        return sections.join("<br><br>")
    }

    P5Support.DataSource {
        id: runner
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source)
            try {
                root.running = JSON.parse(data["stdout"]).running || []
            } catch (e) {
                root.running = []
            }
        }
    }

    Timer {
        interval: 15000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: runner.connectSource(root.command)
    }

    // Styled like the System Monitor's text-only face beside it: a colour swatch and the value, no name.
    // With nothing running it is zero wide, so the panel shows no trace of it. Clicking opens the list.
    compactRepresentation: MouseArea {
        Layout.minimumWidth: root.active ? row.implicitWidth + Kirigami.Units.smallSpacing * 2 : 0
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth

        hoverEnabled: true
        cursorShape: root.active ? Qt.PointingHandCursor : Qt.ArrowCursor
        // The press itself closes an open popup, so go by how it was before the press.
        property bool wasExpanded: false
        onPressed: wasExpanded = root.expanded
        onClicked: root.expanded = !wasExpanded

        RowLayout {
            id: row
            anchors.centerIn: parent
            visible: root.active
            spacing: Kirigami.Units.smallSpacing

            Rectangle {
                Layout.preferredWidth: Math.round(Kirigami.Units.smallSpacing * 1.25)
                Layout.preferredHeight: Math.round(label.implicitHeight * 0.8)
                color: "#2496ed"
            }
            PlasmaComponents.Label {
                id: label
                text: root.running.length
            }
        }
    }
}
