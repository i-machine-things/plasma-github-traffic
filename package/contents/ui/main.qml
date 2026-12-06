import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import "format.js" as Fmt

PlasmoidItem {
    id: root

    // Last summary printed by the helper (see code/github_traffic.py).
    property var traffic: null
    property bool busy: false
    property string errorText: ""
    property var warnings: []
    // 0 = views, 1 = clones, 2 = referrers; kept here so the popup remembers it.
    property int metric: 0
    // The theme accent nudged toward the text colour, so bars keep at least
    // 3:1 contrast on both light and dark backgrounds.
    readonly property color barColor: Kirigami.ColorUtils.tintWithAlpha(
        Kirigami.Theme.highlightColor, Kirigami.Theme.textColor, 0.25)
    // Run an online fetch as soon as the pending offline summary returns.
    property bool fetchAfterSummary: false

    readonly property string helper: decodeURIComponent(
        Qt.resolvedUrl("../code/github_traffic.py").toString().replace(/^file:\/\//, ""))

    function quote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }

    function command(offline) {
        let c = "python3 " + quote(helper) + " --days " + Plasmoid.configuration.days;
        const repos = Plasmoid.configuration.repos.trim();
        if (repos.length > 0) {
            c += " --repos " + quote(repos);
        }
        if (Plasmoid.configuration.includeForks) {
            c += " --forks";
        }
        if (offline) {
            c += " --offline";
        }
        return c;
    }

    function refresh() {
        if (busy) {
            return;
        }
        busy = true;
        runner.connectSource(command(false));
    }

    // Re-read saved history (fast, no network), optionally followed by a fetch.
    function summarize(thenFetch) {
        fetchAfterSummary = fetchAfterSummary || thenFetch;
        runner.connectSource(command(true));
    }

    P5Support.DataSource {
        id: runner
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source);
            const online = source.indexOf("--offline") < 0;
            if (online) {
                root.busy = false;
            }
            try {
                const parsed = JSON.parse(data["stdout"]);
                root.traffic = parsed;
                if (online || parsed.error) {
                    root.errorText = parsed.error;
                    root.warnings = parsed.warnings;
                }
            } catch (e) {
                const lines = (data["stderr"] || "").trim().split("\n");
                root.errorText = lines[lines.length - 1] || i18n("Could not read traffic data");
            }
            if (!online && root.fetchAfterSummary) {
                root.fetchAfterSummary = false;
                root.refresh();
            } else if (online && root.traffic && root.traffic.days !== Plasmoid.configuration.days) {
                // The period changed while this fetch was running.
                root.summarize(false);
            }
        }
    }

    Timer {
        interval: Math.max(10, Plasmoid.configuration.refreshMinutes) * 60000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }

    // Settings that change which repos are shown need a fetch; the period only
    // needs the saved history re-summarized.
    Timer {
        id: settingsChanged
        interval: 500
        onTriggered: root.summarize(true)
    }

    Connections {
        target: Plasmoid.configuration
        function onDaysChanged() { root.summarize(false); }
        function onReposChanged() { settingsChanged.restart(); }
        function onIncludeForksChanged() { settingsChanged.restart(); }
    }

    Component.onCompleted: summarize(true)

    Plasmoid.icon: "office-chart-bar"
    Plasmoid.status: errorText ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Refresh")
            icon.name: "view-refresh"
            enabled: !root.busy
            onTriggered: root.refresh()
        }
    ]

    toolTipMainText: i18n("GitHub traffic")
    toolTipSubText: {
        if (errorText) {
            return errorText;
        }
        if (!traffic) {
            return "";
        }
        return i18np("%2 views · %3 clones in the last day",
                     "%2 views · %3 clones in the last %1 days",
                     traffic.days,
                     Fmt.compact(traffic.totals.views),
                     Fmt.compact(traffic.totals.clones));
    }

    switchWidth: Kirigami.Units.gridUnit * 14
    switchHeight: Kirigami.Units.gridUnit * 14

    compactRepresentation: CompactRepresentation {}
    fullRepresentation: FullRepresentation {}
}
