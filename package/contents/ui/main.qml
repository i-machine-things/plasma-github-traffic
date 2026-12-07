import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.notification
import "format.js" as Fmt

PlasmoidItem {
    id: root

    // What a summary depends on; one made for other settings is not shown.
    readonly property string currentKey: [Plasmoid.configuration.days, Plasmoid.configuration.repos.trim(),
                                          Plasmoid.configuration.includeForks].join("\n")
    // Last summary printed by the helper (see code/github_traffic.py), the
    // settings it was made for, and the request it answered.
    property var summary: null
    property string summaryKey: ""
    property int summarySeq: -1
    property int nextSeq: 0
    readonly property var traffic: summaryKey === currentKey ? summary : null
    // Problems reported for other settings no longer apply.
    // Alerts not yet seen in the Activity tab; seenBefore keeps the mark from
    // before the tab was opened, so the new rows stay highlighted while open.
    readonly property var alerts: traffic && traffic.alerts ? traffic.alerts : []
    readonly property int unseen: alerts.filter(a => (a.found || "") > Plasmoid.configuration.alertsSeen).length
    property string seenBefore: Plasmoid.configuration.alertsSeen

    function markAlertsSeen() {
        if (!expanded || metric !== 4 || unseen === 0) {
            return;
        }
        seenBefore = Plasmoid.configuration.alertsSeen;
        Plasmoid.configuration.alertsSeen = alerts.reduce((m, a) => (a.found || "") > m ? a.found : m, "");
    }
    onExpandedChanged: () => {
        if (!root.expanded) {
            seenBefore = Plasmoid.configuration.alertsSeen;
        }
        markAlertsSeen();
    }
    onMetricChanged: markAlertsSeen()
    onAlertsChanged: markAlertsSeen()

    onCurrentKeyChanged: {
        errorText = "";
        warnings = [];
    }
    property bool busy: false
    property double busySince: 0
    property bool checkingAlerts: false
    property string errorText: ""
    property var warnings: []
    // 0 = views, 1 = clones, 2 = referrers, 3 = repos, 4 = activity; kept here so the popup remembers it.
    property int metric: 0
    // The theme accent nudged toward the text colour, so bars keep at least
    // 3:1 contrast on both light and dark backgrounds.
    readonly property color barColor: Kirigami.ColorUtils.tintWithAlpha(
        Kirigami.Theme.highlightColor, Kirigami.Theme.textColor, 0.25)
    // A fetch asked for by a settings change; starts once nothing else runs.
    property bool fetchAfterSummary: false
    // Running helper commands: command -> {online, settings, seq} or {action}.
    property var jobs: ({})
    // A repository status change in progress ("owner/repo"), and its last error.
    property string changingRepo: ""
    property string changeError: ""

    readonly property string helper: decodeURIComponent(
        Qt.resolvedUrl("../code/github_traffic.py").toString().replace(/^file:\/\//, ""))

    function quote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'";
    }

    function run(online) {
        const c = command(!online);
        jobs[c] = { online: online, settings: currentKey, seq: nextSeq++ };
        runner.connectSource(c);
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

    // Only the issue check, between full refreshes (which also do it).
    function checkAlerts() {
        if (busy || checkingAlerts || !Plasmoid.configuration.notifyNew) {
            return;
        }
        checkingAlerts = true;
        const c = command(false) + " --alerts-only";
        jobs[c] = { alerts: true };
        runner.connectSource(c);
    }

    // Make a repository public/private or (un)archive it. The popup asks first.
    function changeRepo(fullName, option, value) {
        if (changingRepo !== "") {
            return;
        }
        changingRepo = fullName;
        changeError = "";
        const c = "python3 " + quote(helper) + " " + option + " " + quote(fullName) + " " + value;
        jobs[c] = { action: true };
        runner.connectSource(c);
    }

    function announce(items) {
        if (!Plasmoid.configuration.notifyNew || !items || items.length === 0) {
            return;
        }
        // A burst becomes one summary, not a stack of popups.
        if (items.length > 3) {
            alert.createObject(root, {
                title: i18np("%1 new issue or pull request", "%1 new issues and pull requests", items.length),
                text: items.slice(0, 5).map(i => i.name + " #" + i.number + ": " + i.title).join("\n"),
                url: "https://github.com/notifications",
            }).sendEvent();
            return;
        }
        for (const i of items) {
            alert.createObject(root, {
                title: (i.kind === "pr" ? i18n("New pull request in %1", i.name)
                                        : i18n("New issue in %1", i.name)),
                text: i18n("#%1 %2 (by %3)", i.number, i.title, i.author),
                url: i.url,
            }).sendEvent();
        }
    }

    Component {
        id: alert
        Notification {
            property string url
            componentName: "plasma_workspace"
            eventId: "notification"
            iconName: "office-chart-bar"
            autoDelete: false
            defaultAction: NotificationAction {
                label: i18n("Open")
                onActivated: Qt.openUrlExternally(url)
            }
            onClosed: destroy()
        }
    }

    function refresh() {
        // A helper that never answered must not block refreshes for good.
        if (busy && Date.now() - busySince < 10 * 60000) {
            return;
        }
        busy = true;
        busySince = Date.now();
        fetchAfterSummary = false;
        run(true);
    }

    // Re-read saved history (fast, no network), optionally followed by a fetch.
    function summarize(thenFetch) {
        fetchAfterSummary = fetchAfterSummary || thenFetch;
        run(false);
    }

    P5Support.DataSource {
        id: runner
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source);
            const job = root.jobs[source] || { online: false, settings: "", seq: -1 };
            delete root.jobs[source];
            if (job.alerts) {
                root.checkingAlerts = false;
                try {
                    const items = JSON.parse(data["stdout"]).newItems;
                    root.announce(items);
                    if (items && items.length > 0) {
                        root.summarize(false);  // show them in the Activity tab
                    }
                } catch (e) {
                }
                return;
            }
            if (job.action) {
                root.changingRepo = "";
                try {
                    const result = JSON.parse(data["stdout"]);
                    root.changeError = result.ok ? "" : result.error;
                } catch (e) {
                    const lines = (data["stderr"] || "").trim().split("\n");
                    root.changeError = lines[lines.length - 1] || i18n("Could not change the repository");
                }
                root.summarize(false);  // the helper saved the new state
                return;
            }
            const current = job.settings === root.currentKey;
            // Replies can arrive out of order: an older request's reply must
            // not replace what a newer one already showed.
            const newest = !(root.summaryKey === job.settings && job.seq < root.summarySeq);
            if (job.online) {
                root.busy = false;
                // The helper has already marked these items as seen, so they are
                // announced whatever the settings are now.
                try {
                    root.announce(JSON.parse(data["stdout"]).newItems);
                } catch (e) {
                }
            }
            // An online reply for the current settings always reports how the
            // fetch went; only the newest reply may replace the summary.
            let resummarize = false;
            if (current && (newest || job.online)) {
                try {
                    const parsed = JSON.parse(data["stdout"]);
                    if (parsed.totals && newest) {
                        root.summary = parsed;
                        root.summaryKey = job.settings;
                        root.summarySeq = job.seq;
                    } else if (parsed.totals && !parsed.error) {
                        // Newer data was saved than the summary on screen shows.
                        resummarize = true;
                    }
                    if (job.online || parsed.error) {
                        root.errorText = parsed.error;
                        root.warnings = parsed.warnings;
                    }

                } catch (e) {
                    const lines = (data["stderr"] || "").trim().split("\n");
                    root.errorText = lines[lines.length - 1] || i18n("Could not read traffic data");
                }
            }
            if (resummarize) {
                root.summarize(false);
            } else if (root.fetchAfterSummary && !root.busy) {
                root.refresh();
            } else if (job.online && !current) {
                // Settings changed while this fetch ran: show the saved data for the new ones.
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

    Timer {
        interval: Math.max(2, Plasmoid.configuration.alertMinutes) * 60000
        running: Plasmoid.configuration.notifyNew
        repeat: true
        onTriggered: root.checkAlerts()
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
    Plasmoid.status: errorText || unseen > 0 ? PlasmaCore.Types.NeedsAttentionStatus : PlasmaCore.Types.ActiveStatus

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
        const fresh = unseen > 0 ? i18np("1 new issue or pull request", "%1 new issues and pull requests", unseen) + "\n" : "";
        return fresh + i18np("%2 views · %3 clones in the last day",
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
