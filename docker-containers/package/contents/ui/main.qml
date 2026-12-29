import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // From contents/code/docker_status.py: [{ name, image, status, project, memBytes, health, state }]
    property var running: []
    readonly property bool active: running.length > 0
    readonly property var groups: groupsOf(running)
    readonly property real memTotal: memOf(running)
    // Which project groups are open in the popup. Kept here, apart from the data, so a refresh leaves it alone.
    property var openGroups: ({})
    readonly property string scriptPath: decodeURIComponent(Qt.resolvedUrl("../code/docker_status.py").toString().replace(/^file:\/\//, ""))
    readonly property string command: "python3 -I '" + scriptPath + "'"

    preferredRepresentation: compactRepresentation
    toolTipMainText: running.length + (running.length === 1 ? " container" : " containers") + " running"
    toolTipSubText: summaryText()
    // Rich text also escapes the tooltip's eight-line cap, which would cut off the last lines.
    toolTipTextFormat: Text.RichText

    function sizeText(bytes) {
        if (!bytes) return ""
        if (bytes >= 1024 ** 3) return (bytes / 1024 ** 3).toFixed(1) + " GiB"
        return Math.round(bytes / 1024 ** 2) + " MiB"
    }
    function htmlEscape(text) { return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function memOf(containers) { return containers.reduce((sum, c) => sum + (c.memBytes || 0), 0) }

    // One entry per compose project, alphabetical, with the containers that have none last.
    function groupsOf(containers) {
        const byProject = {}
        for (const c of containers) {
            const project = c.project || ""
            if (!byProject[project]) byProject[project] = []
            byProject[project].push(c)
        }
        // Sorted by name, because Docker's newest-first order would reshuffle rows when a container is recreated.
        return Object.keys(byProject)
            .sort((a, b) => (a === "") - (b === "") || a.localeCompare(b))
            .map(project => ({
                project: project,
                name: project || "Other containers",
                containers: byProject[project].sort((a, b) => a.name.localeCompare(b.name))
            }))
    }

    // The tooltip can't scroll, so it sums up by project and names only containers that need attention.
    function summaryText() {
        if (!active) return ""
        const lines = groups.map(g => {
            const mem = sizeText(memOf(g.containers))
            return htmlEscape(g.name) + " — " + g.containers.length + (mem ? " · " + mem : "")
        })
        if (memTotal > 0) lines.push("", "Total RAM: " + sizeText(memTotal))
        for (const kind of ["unhealthy", "restarting", "paused"]) {
            const names = running.filter(c => (c.state === "running" ? c.health : c.state) === kind).map(c => htmlEscape(c.name))
            if (!names.length) continue
            const more = names.length > 3 ? " and " + (names.length - 3) + " more" : ""
            lines.push("<b>" + names.length + " " + kind + ": " + names.slice(0, 3).join(", ") + more + "</b>")
        }
        lines.push("<i>Click for the full list</i>")
        return lines.join("<br>")
    }

    function toggleGroup(project) {
        const next = Object.assign({}, openGroups)
        next[project] = !next[project]
        openGroups = next
    }

    // The popup list as flat rows: a header per project, then its containers when open. A search opens every match.
    function rowsFor(query) {
        const rows = []
        for (const g of groups) {
            const shown = query ? g.containers.filter(c => [c.name, c.image, c.project].some(t => String(t).toLowerCase().includes(query))) : g.containers
            if (!shown.length) continue
            const open = query !== "" || openGroups[g.project] === true
            const count = shown.length < g.containers.length ? shown.length + " of " + g.containers.length
                                                           : shown.length + (shown.length === 1 ? " container" : " containers")
            rows.push({ key: "project " + g.project, isHeader: true, project: g.project, open: open, title: g.name,
                        detail: count, memText: sizeText(memOf(shown)), mark: "", tip: "" })
            if (!open) continue
            for (const c of shown) {
                rows.push({ key: "container " + c.name, isHeader: false, project: g.project, open: false, title: c.name,
                            // The dot already shows health, so it is left out of the uptime.
                            detail: c.status.replace(/\s*\((healthy|unhealthy|health: starting)\)/, ""),
                            memText: sizeText(c.memBytes),
                            mark: c.state === "paused" ? "paused" : c.state === "restarting" ? "starting" : c.health,
                            tip: c.name + "\n" + c.image + "\n" + c.status })
            }
        }
        return rows
    }

    // Plasma 6.6 builds the panel view only when a popup view exists too. Clicking opens it: the container list.
    fullRepresentation: PlasmaExtras.Representation {
        id: popup

        Layout.minimumWidth: Kirigami.Units.gridUnit * 20
        Layout.minimumHeight: Kirigami.Units.gridUnit * 18
        Layout.preferredWidth: Kirigami.Units.gridUnit * 28
        Layout.preferredHeight: Kirigami.Units.gridUnit * 30

        readonly property string query: searchField.text.trim().toLowerCase()
        readonly property var rows: root.rowsFor(query)

        // Edit the model in place: replacing it on every refresh would throw the list back to the top.
        function syncRows() {
            const keys = new Set(rows.map(r => r.key))
            for (let i = model.count - 1; i >= 0; --i)
                if (!keys.has(model.get(i).key)) model.remove(i)
            rows.forEach((row, i) => {
                let at = i
                while (at < model.count && model.get(at).key !== row.key) ++at
                if (at === model.count) {
                    model.insert(i, row)
                } else {
                    if (at !== i) model.move(at, i, 1)
                    model.set(i, row)
                }
            })
        }
        onRowsChanged: syncRows()
        Component.onCompleted: syncRows()
        onQueryChanged: Qt.callLater(list.positionViewAtBeginning)

        // Ready to type on opening; the next opening starts from the overview again.
        Connections {
            target: root
            function onExpandedChanged() {
                if (root.expanded) Qt.callLater(searchField.forceActiveFocus)
                else searchField.clear()
            }
        }

        ListModel { id: model }

        header: PlasmaExtras.PlasmoidHeading {
            visible: root.active
            contentItem: ColumnLayout {
                spacing: Kirigami.Units.smallSpacing

                Kirigami.Heading {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.smallSpacing
                    level: 4
                    elide: Text.ElideRight
                    text: root.toolTipMainText + (root.memTotal > 0 ? " · " + root.sizeText(root.memTotal) + " RAM" : "")
                }
                PlasmaExtras.SearchField {
                    id: searchField
                    Layout.fillWidth: true
                    // Escape clears a search first; with nothing to clear it closes the popup as usual.
                    Keys.onEscapePressed: event => {
                        if (text !== "") clear()
                        else event.accepted = false
                    }
                }
            }
        }

        contentItem: PlasmaComponents.ScrollView {
            // A long name is elided, so there is never anything to scroll sideways.
            PlasmaComponents.ScrollBar.horizontal.policy: PlasmaComponents.ScrollBar.AlwaysOff

            ListView {
                id: list
                model: model
                currentIndex: -1
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                delegate: PlasmaComponents.ItemDelegate {
                    id: entry

                    required property bool isHeader
                    required property bool open
                    required property string project
                    required property string title
                    required property string detail
                    required property string memText
                    required property string mark
                    required property string tip
                    // Headers fold their group, except during a search, which holds every match open.
                    readonly property bool clickable: isHeader && popup.query === ""

                    width: ListView.view.width
                    hoverEnabled: clickable
                    down: clickable && pressed
                    onClicked: if (clickable) root.toggleGroup(project)

                    HoverHandler {
                        id: hover
                        cursorShape: entry.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
                    }
                    PlasmaComponents.ToolTip {
                        visible: !entry.isHeader && hover.hovered
                        delay: Kirigami.Units.toolTipDelay
                        text: entry.tip
                    }

                    contentItem: RowLayout {
                        spacing: Kirigami.Units.smallSpacing * 2

                        // Chevron or health dot, in equal boxes so that the names line up.
                        Item {
                            Layout.leftMargin: entry.isHeader ? 0 : Kirigami.Units.gridUnit
                            Layout.preferredWidth: Kirigami.Units.iconSizes.small
                            Layout.preferredHeight: Kirigami.Units.iconSizes.small

                            Kirigami.Icon {
                                anchors.fill: parent
                                visible: entry.isHeader
                                source: entry.open ? "arrow-down" : "arrow-right"
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                visible: !entry.isHeader
                                width: Math.round(Kirigami.Units.smallSpacing * 2.5)
                                height: width
                                radius: width / 2
                                color: entry.mark === "healthy" ? Kirigami.Theme.positiveTextColor
                                     : entry.mark === "unhealthy" ? Kirigami.Theme.negativeTextColor
                                     : entry.mark === "starting" ? Kirigami.Theme.neutralTextColor
                                     : entry.mark === "paused" ? "transparent"
                                     : Kirigami.Theme.disabledTextColor
                                border.width: entry.mark === "paused" ? 2 : 0
                                border.color: Kirigami.Theme.disabledTextColor
                            }
                        }
                        PlasmaComponents.Label {
                            Layout.fillWidth: true
                            text: entry.title
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            font.bold: entry.isHeader
                        }
                        PlasmaComponents.Label {
                            // Capped so that a long status can't squeeze out the name; the tooltip has it in full.
                            Layout.maximumWidth: entry.width * 0.38
                            text: entry.detail
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            opacity: 0.7
                        }
                        PlasmaComponents.Label {
                            Layout.minimumWidth: memWidth.advanceWidth
                            horizontalAlignment: Text.AlignRight
                            text: entry.memText
                            font.bold: entry.isHeader

                            TextMetrics { id: memWidth; text: "1023 MiB" }
                        }
                    }
                }

                PlasmaExtras.PlaceholderMessage {
                    parent: list
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.gridUnit * 4
                    visible: list.count === 0
                    text: root.active ? "No containers match" : "No containers running"
                }
            }
        }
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
