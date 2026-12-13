import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // Last good reading from contents/code/usage.py; null until the first one.
    property var usage: null
    property string error: ""
    property double now: Date.now()

    readonly property bool showUsed: Plasmoid.configuration.showUsed
    // The script keeps numbers under about 5 minutes old; older than this means live checks are failing.
    readonly property bool stale: !!usage && !!usage.fetchedAtMs && now - usage.fetchedAtMs > 15 * 60000
    readonly property string scriptPath: decodeURIComponent(Qt.resolvedUrl("../code/usage.py").toString().replace(/^file:\/\//, ""))
    readonly property string command: "python3 -I '" + scriptPath + "'"
    readonly property var windows: [
        { letter: "S", key: "session", title: "Session (5 h)", lengthMs: 5 * 3600000 },
        { letter: "W", key: "weekly", title: "Weekly", lengthMs: 7 * 86400000 }
    ]

    preferredRepresentation: compactRepresentation
    // Plasma 6.6 builds the panel view only when a popup view exists too. The popup opens from the
    // keyboard (Enter on the focused widget) and shows the same details as the tooltip.
    fullRepresentation: PlasmaComponents.Label {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 22
        padding: Kirigami.Units.largeSpacing
        text: root.tooltipText()
        textFormat: Text.RichText
        wrapMode: Text.WordWrap
    }
    toolTipMainText: "Claude usage"
    toolTipSubText: tooltipText()
    toolTipTextFormat: Text.RichText

    // A window whose reset time has passed is back to 0% used, even before the next check.
    function hasReset(w) { return !!w && w.resetsAtMs !== null && w.resetsAtMs <= now }
    function usedOf(w) { return !w ? NaN : (hasReset(w) ? 0 : w.used) }
    function leftOf(w) { const used = usedOf(w); return isNaN(used) ? NaN : Math.max(0, 100 - used) }
    function shownOf(w) { return showUsed ? usedOf(w) : leftOf(w) }
    function percentText(value) { return isNaN(value) ? "–" : Math.round(value) + "%" }

    // Share of the window still to run, 0..1; NaN when unknown.
    function timeLeftOf(w, lengthMs) {
        if (!w || w.resetsAtMs === null || hasReset(w)) return NaN
        return Math.max(0, Math.min(1, (w.resetsAtMs - now) / lengthMs))
    }
    // Where the bar would stand if usage were spread evenly until the reset.
    function markOf(w, lengthMs) {
        const timeLeft = timeLeftOf(w, lengthMs)
        return showUsed ? 1 - timeLeft : timeLeft
    }
    // Forecast at the average pace since the window began; null in its first tenth, where it is noise.
    function forecastOf(w, lengthMs) {
        const timeLeft = timeLeftOf(w, lengthMs)
        if (isNaN(timeLeft) || 1 - timeLeft < 0.1) return null
        const elapsedMs = (1 - timeLeft) * lengthMs
        const projected = w.used / (1 - timeLeft)
        let runsOutAtMs = null
        if (w.used >= 100) runsOutAtMs = now
        else if (projected > 100) runsOutAtMs = now + (100 - w.used) * elapsedMs / w.used
        return { projected: projected, runsOutAtMs: runsOutAtMs, earlyMs: runsOutAtMs === null ? 0 : w.resetsAtMs - runsOutAtMs }
    }
    // -1 no data; 0 fine; 1 on course to (nearly) hit the limit, or low;
    // 2 low and running out well before the reset, or almost gone.
    function levelOf(w, lengthMs) {
        const left = leftOf(w)
        if (isNaN(left)) return -1
        const forecast = forecastOf(w, lengthMs)
        if (left <= 5 || (left <= 25 && forecast && forecast.earlyMs > lengthMs * 0.05)) return 2
        if (left <= 15 || (forecast && forecast.projected >= 90)) return 1
        return 0
    }
    function textColorOf(level) {
        if (level < 0) return Kirigami.Theme.disabledTextColor
        if (level === 2) return Kirigami.Theme.negativeTextColor
        if (level === 1) return Kirigami.Theme.neutralTextColor
        return Kirigami.Theme.textColor
    }
    function barColorOf(level) { return level > 0 ? textColorOf(level) : Kirigami.Theme.highlightColor }

    function durationText(ms) {
        let minutes = Math.max(1, Math.round(ms / 60000))
        const days = Math.floor(minutes / 1440)
        minutes -= days * 1440
        const hours = Math.floor(minutes / 60)
        minutes -= hours * 60
        if (days > 0) return days + " d " + hours + " h"
        if (hours > 0) return hours + " h " + minutes + " min"
        return minutes + " min"
    }
    function whenText(ms) {
        // Reset times arrive a fraction of a second early (10:59:59.69); show the minute they mean.
        ms = Math.round(ms / 60000) * 60000
        const date = new Date(ms)
        const time = date.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
        const day = t => new Date(t).toDateString()
        if (day(ms) === day(now)) return "today " + time
        if (day(ms) === day(now + 86400000)) return "tomorrow " + time
        return date.toLocaleDateString(Qt.locale(), "ddd d MMM") + ", " + time
    }

    function paceText(w, lengthMs) {
        const forecast = forecastOf(w, lengthMs)
        if (!forecast) return ""
        if (w.used >= 100) return "<br>Limit reached"
        if (forecast.runsOutAtMs !== null)
            return "<br>At this pace it runs out " + whenText(forecast.runsOutAtMs) + ", " + durationText(forecast.earlyMs) + " before the reset"
        return "<br>At this pace: about " + Math.round(forecast.projected) + "% used by the reset"
    }
    function windowText(title, w, lengthMs, withReset) {
        if (!w) return "<b>" + title + "</b>: not reported"
        const text = "<b>" + title + "</b>: " + percentText(leftOf(w)) + " left (" + percentText(usedOf(w)) + " used)"
        if (!withReset || w.resetsAtMs === null) return text
        if (hasReset(w)) return text + "<br>reset " + whenText(w.resetsAtMs)
        return text + "<br>resets " + whenText(w.resetsAtMs) + ", in " + durationText(w.resetsAtMs - now) + (lengthMs ? paceText(w, lengthMs) : "")
    }
    function liveErrorText() {
        switch (usage.liveError) {
        case "login-expired":
            return "Live updates paused: Claude Code's login " + (usage.loginExpiresAtMs ? "expired " + whenText(usage.loginExpiresAtMs) : "has expired") + ". Open Claude Code to renew it."
        case "no-login": return "Live updates off: Claude Code isn't signed in."
        case "slow-down": return "Anthropic asked to check less often; trying again later."
        case "offline": return "Couldn't reach Anthropic; trying again in a few minutes."
        case "failed": return "Anthropic's usage check failed; trying again in a few minutes."
        case "unexpected": return "Anthropic's answer has changed shape; the widget needs an update."
        default: return ""
        }
    }
    function tooltipText() {
        if (!usage) return error || "Reading usage…"
        const weekly = [windowText(windows[1].title, usage.weekly, windows[1].lengthMs, true)]
        for (const scoped of usage.scoped || []) {
            // Show the scoped reset only when it differs from the weekly one.
            const sameReset = usage.weekly && Math.abs((scoped.resetsAtMs || 0) - (usage.weekly.resetsAtMs || 0)) < 60000
            weekly.push(windowText("Weekly, " + scoped.name, scoped, 0, !sameReset))
        }
        const footer = []
        if (usage.fetchedAtMs) {
            const age = now - usage.fetchedAtMs
            footer.push("Updated " + (age < 60000 ? "just now" : durationText(age) + " ago"))
        }
        const live = liveErrorText()
        if (live) footer.push(live)
        if (error) footer.push(error)
        footer.push("Mark on each bar: an even pace until the reset")
        footer.push("Click to show " + (showUsed ? "what is left" : "what is used"))
        return [windowText(windows[0].title, usage.session, windows[0].lengthMs, true), weekly.join("<br>"), "<i>" + footer.join("<br>") + "</i>"].join("<br><br>")
    }

    P5Support.DataSource {
        id: runner
        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            disconnectSource(source)
            root.now = Date.now()
            let result
            try {
                result = JSON.parse(data["stdout"])
            } catch (e) {
                root.error = "Could not run usage.py: " + (data["stderr"] || e)
                return
            }
            // On failure keep the last reading: the tooltip shows its age and the error.
            if (result.ok) root.usage = result
            root.error = result.ok ? "" : result.error
        }
    }

    // The script decides whether to ask Anthropic (at most every 5 minutes); this only re-reads.
    Timer {
        interval: 30000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            root.now = Date.now()
            runner.connectSource(root.command)
        }
    }

    compactRepresentation: MouseArea {
        id: compact

        readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
        // Two rows need about two lines of the small font; a thinner panel gets one row.
        readonly property bool oneRow: !vertical && height < metrics.height * 2.2

        Layout.minimumWidth: vertical ? -1 : grid.implicitWidth + Kirigami.Units.smallSpacing * 2
        Layout.preferredWidth: Layout.minimumWidth
        Layout.minimumHeight: vertical ? grid.implicitHeight + Kirigami.Units.smallSpacing * 2 : -1
        Layout.preferredHeight: Layout.minimumHeight

        hoverEnabled: true
        onClicked: Plasmoid.configuration.showUsed = !Plasmoid.configuration.showUsed

        // Fixed column widths so the two rows line up whatever the numbers are.
        TextMetrics {
            id: metrics
            font.family: Kirigami.Theme.smallFont.family
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            font.bold: true
            text: "100%"
        }
        TextMetrics {
            id: letterMetrics
            font: Kirigami.Theme.smallFont
            text: "W"
        }

        GridLayout {
            id: grid
            anchors.centerIn: parent
            columns: compact.oneRow ? 2 : 1
            rowSpacing: 0
            columnSpacing: Kirigami.Units.largeSpacing

            Repeater {
                model: root.windows

                delegate: RowLayout {
                    id: row
                    required property var modelData
                    readonly property var win: root.usage ? root.usage[modelData.key] : null
                    readonly property int level: root.levelOf(win, modelData.lengthMs)
                    spacing: Kirigami.Units.smallSpacing
                    opacity: root.stale ? 0.5 : 1

                    PlasmaComponents.Label {
                        text: row.modelData.letter
                        font: Kirigami.Theme.smallFont
                        opacity: 0.7
                        Layout.minimumWidth: letterMetrics.width
                    }
                    PlasmaComponents.Label {
                        text: root.percentText(root.shownOf(row.win))
                        color: root.textColorOf(row.level)
                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                        font.bold: true
                        horizontalAlignment: Text.AlignRight
                        Layout.minimumWidth: metrics.width
                    }
                    Rectangle {
                        visible: !compact.vertical
                        Layout.preferredWidth: Math.round(Kirigami.Units.gridUnit * 2.5)
                        Layout.preferredHeight: Math.round(Kirigami.Units.smallSpacing * 1.5)
                        Layout.alignment: Qt.AlignVCenter
                        radius: height / 2
                        color: Qt.alpha(Kirigami.Theme.textColor, 0.2)

                        Rectangle {
                            readonly property real value: root.shownOf(row.win)
                            width: parent.width * (isNaN(value) ? 0 : Math.min(100, value)) / 100
                            height: parent.height
                            radius: parent.radius
                            color: root.barColorOf(row.level)
                        }
                        // Even-pace mark: a bar short of it (left view) means usage is outrunning the clock.
                        Rectangle {
                            readonly property real mark: root.markOf(row.win, row.modelData.lengthMs)
                            visible: !isNaN(mark)
                            x: Math.round(parent.width * mark - width / 2)
                            anchors.verticalCenter: parent.verticalCenter
                            width: 2
                            height: parent.height + 4
                            radius: 1
                            color: Kirigami.Theme.textColor
                        }
                    }
                }
            }
        }
    }
}
