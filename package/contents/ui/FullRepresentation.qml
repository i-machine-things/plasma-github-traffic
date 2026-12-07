import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PC3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import "format.js" as Fmt

ColumnLayout {
    id: full

    readonly property var t: root.traffic
    // Saved data exists once at least one online fetch has succeeded.
    readonly property bool hasData: t !== null && t.lastFetch !== ""
    readonly property bool showingRepos: root.metric < 2
    readonly property bool showingStatus: root.metric === 3
    readonly property bool showingActivity: root.metric === 4
    // A status change waiting for the user's confirmation, or null.
    property var pending: null
    readonly property string key: root.metric === 1 ? "clones" : "views"
    readonly property string uniqueKey: root.metric === 1 ? "cloneUniques" : "viewUniques"

    // kind: "exact" (GitHub's figure), "upTo" (summed daily uniques over a
    // fully known period: an upper bound) or "partial" (some days unknown).
    function uniquesText(count, kind) {
        if (kind === "exact") {
            return i18n("%1 unique", Fmt.compact(count));
        }
        if (kind === "upTo") {
            return i18n("up to %1 unique", Fmt.compactUp(count));
        }
        return i18n("%1 unique, partial", Fmt.compact(count));
    }

    function uniquesCell(count, kind) {
        if (kind === "exact") {
            return Fmt.compact(count);
        }
        return kind === "upTo" ? "≤" + Fmt.compactUp(count) : "–";
    }

    function previousTooltip(previous) {
        if (!hasData || previous === null || previous === undefined) {
            return "";
        }
        return i18np("Previous day: %2", "Previous %1 days: %2", t.days, Fmt.compact(previous));
    }

    // Every selected repository, traffic or not, for the Repos tab.
    readonly property var statusRows: hasData ? t.repos.slice().sort((a, b) => a.label.localeCompare(b.label)) : []

    // "5 min ago", "3 h ago", "2 days ago" for an ISO time.
    function ago(iso) {
        const minutes = Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000));
        if (minutes < 60) {
            return i18np("%1 min ago", "%1 min ago", minutes);
        }
        const hours = Math.round(minutes / 60);
        if (hours < 24) {
            return i18np("%1 h ago", "%1 h ago", hours);
        }
        return i18np("%1 day ago", "%1 days ago", Math.round(hours / 24));
    }

    function statusText(repo) {
        const parts = [repo.private ? i18n("Private") : i18n("Public")];
        if (repo.archived) {
            parts.push(i18n("Archived"));
        }
        return parts.join(" · ");
    }

    function ask(repo, option, value) {
        root.changeError = "";
        const n = repo.label;
        if (option === "--set-visibility") {
            pending = value === "public"
                ? { repo: repo.fullName, option: option, value: value, confirm: i18n("Make public"),
                    text: i18n("Make %1 public? Anyone will be able to see its code, history and issues.", n) }
                : { repo: repo.fullName, option: option, value: value, confirm: i18n("Make private"),
                    text: i18n("Make %1 private? It loses its stars and watchers, and public forks are split off.", n) };
        } else {
            pending = value === "true"
                ? { repo: repo.fullName, option: option, value: value, confirm: i18n("Archive"),
                    text: i18n("Archive %1? It becomes read-only: no pushes, issues or pull requests until it is unarchived.", n) }
                : { repo: repo.fullName, option: option, value: value, confirm: i18n("Unarchive"),
                    text: i18n("Unarchive %1? It becomes writable again.", n) };
        }
    }

    readonly property var repoRows: {
        if (!hasData) {
            return [];
        }
        const k = key;
        return t.repos
            .filter(r => !Plasmoid.configuration.hideInactive || r[k] > 0)
            .sort((a, b) => b[k] - a[k] || a.label.localeCompare(b.label));
    }

    Layout.preferredWidth: Kirigami.Units.gridUnit * 24
    Layout.preferredHeight: Kirigami.Units.gridUnit * 30
    Layout.minimumWidth: Kirigami.Units.gridUnit * 18
    Layout.minimumHeight: Kirigami.Units.gridUnit * 18
    spacing: Kirigami.Units.smallSpacing

    // ---- Headline numbers ------------------------------------------------
    // A plain Item with fixed thirds: tile widths never feed back into the
    // width they are computed from.
    Item {
        id: kpis
        readonly property real gutter: Kirigami.Units.largeSpacing
        readonly property real tileWidth: Math.max(0, (width - gutter * 2) / 3)
        visible: full.hasData
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.smallSpacing
        Layout.rightMargin: Kirigami.Units.smallSpacing
        implicitHeight: viewsTile.implicitHeight

        StatTile {
            id: viewsTile
            x: 0
            width: kpis.tileWidth
            label: i18n("Views")
            value: full.hasData ? full.t.totals.views : null
            detail: full.hasData ? full.uniquesText(full.t.totals.viewUniques, full.t.totals.viewUniquesKind) : ""
            previous: full.hasData ? full.t.totals.viewsPrev : null
            changeTooltip: full.previousTooltip(full.hasData ? full.t.totals.viewsPrev : null)
        }
        StatTile {
            x: kpis.tileWidth + kpis.gutter
            width: kpis.tileWidth
            label: i18n("Clones")
            value: full.hasData ? full.t.totals.clones : null
            detail: full.hasData ? full.uniquesText(full.t.totals.cloneUniques, full.t.totals.cloneUniquesKind) : ""
            previous: full.hasData ? full.t.totals.clonesPrev : null
            changeTooltip: full.previousTooltip(full.hasData ? full.t.totals.clonesPrev : null)
        }
        StatTile {
            x: (kpis.tileWidth + kpis.gutter) * 2
            width: kpis.tileWidth
            label: i18n("Stars")
            value: full.hasData ? full.t.totals.stars : null
            change: full.hasData ? full.t.totals.starsDelta : null
            changeTooltip: full.hasData && full.t.totals.starsSince
                ? i18n("Change since %1", Fmt.formatDay(full.t.totals.starsSince, "d MMM")) : ""
        }
    }

    // ---- Tabs ----------------------------------------------------------------
    RowLayout {
        visible: full.hasData
        Layout.fillWidth: true
        spacing: 0

        PC3.TabBar {
            id: tabs
            Layout.fillWidth: true
            currentIndex: root.metric
            onCurrentIndexChanged: root.metric = currentIndex

            PC3.TabButton { text: i18n("Views") }
            PC3.TabButton { text: i18n("Clones") }
            PC3.TabButton { text: i18n("Referrers") }
            PC3.TabButton { text: i18n("Repos") }
            PC3.TabButton {
                id: activityTab
                text: i18n("Activity")

                TextMetrics {
                    id: activityText
                    font: activityTab.font
                    text: activityTab.text
                }
                // Pending alerts: a red "!" just after the label.
                Rectangle {
                    visible: root.unseen > 0
                    width: Math.round(activityText.height * 0.95)
                    height: width
                    radius: width / 2
                    color: Kirigami.Theme.negativeTextColor
                    x: Math.round((activityTab.width + activityText.advanceWidth) / 2 + Kirigami.Units.smallSpacing)
                    anchors.verticalCenter: parent.verticalCenter

                    PC3.Label {
                        anchors.centerIn: parent
                        text: "!"
                        color: "white"
                        font.bold: true
                        font.pixelSize: parent.height * 0.8
                    }
                }
                PC3.ToolTip.text: i18np("1 new issue or pull request", "%1 new issues and pull requests", root.unseen)
                PC3.ToolTip.visible: hovered && root.unseen > 0
                PC3.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
        }

        Item {
            Layout.preferredWidth: refreshButton.implicitWidth
            Layout.preferredHeight: refreshButton.implicitHeight

            PC3.ToolButton {
                id: refreshButton
                anchors.fill: parent
                visible: !root.busy
                icon.name: "view-refresh"
                display: PC3.AbstractButton.IconOnly
                text: i18n("Refresh")
                onClicked: root.refresh()

                PC3.ToolTip.text: full.hasData && full.t.lastFetch
                    ? i18n("Refresh (last updated %1)",
                           new Date(full.t.lastFetch).toLocaleString(Qt.locale(), Locale.ShortFormat))
                    : text
                PC3.ToolTip.visible: hovered
                PC3.ToolTip.delay: Kirigami.Units.toolTipDelay
            }
            PC3.BusyIndicator {
                anchors.fill: parent
                visible: root.busy
                running: visible
            }
        }
    }

    // ---- Daily chart -------------------------------------------------------
    DailyBars {
        visible: full.hasData && full.showingRepos
        Layout.fillWidth: true
        Layout.preferredHeight: Kirigami.Units.gridUnit * 6
        Layout.leftMargin: Kirigami.Units.smallSpacing
        Layout.rightMargin: Kirigami.Units.smallSpacing
        Layout.topMargin: Kirigami.Units.smallSpacing
        dates: full.hasData ? full.t.dates : []
        values: full.hasData ? full.t.daily[full.key] : []
        uniques: full.hasData ? full.t.daily[full.uniqueKey] : []
        coverageStart: full.hasData ? full.t.coverageStart : ""
        barColor: root.barColor
        describe: (value, unique) => root.metric === 1
            ? i18n("%1 clones · %2 unique", value, unique)
            : i18n("%1 views · %2 unique", value, unique)
    }

    // ---- Column headers ------------------------------------------------------
    RowLayout {
        visible: full.hasData && !full.showingStatus && !full.showingActivity
                 && (full.showingRepos ? full.repoRows.length > 0 : full.t.referrers.length > 0)
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.smallSpacing * 2
        Layout.rightMargin: Kirigami.Units.smallSpacing * 2 + repoScroll.effectiveScrollBarWidth
        Layout.topMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing
        opacity: 0.7

        PC3.Label {
            text: full.showingRepos ? i18n("Repository")
                                    : i18np("Referrer, last day", "Referrer, last %1 days", full.hasData ? full.t.referrerWindowDays : 14)
            font: Kirigami.Theme.smallFont
            Layout.fillWidth: true
            elide: Text.ElideRight
        }
        PC3.Label {
            visible: full.showingRepos
            text: i18n("Daily")
            font: Kirigami.Theme.smallFont
            Layout.preferredWidth: Kirigami.Units.gridUnit * 4
        }
        PC3.Label {
            text: root.metric === 1 ? i18n("Clones") : i18n("Views")
            font: Kirigami.Theme.smallFont
            horizontalAlignment: Text.AlignRight
            Layout.preferredWidth: Kirigami.Units.gridUnit * 3
        }
        PC3.Label {
            text: i18n("Unique")
            font: Kirigami.Theme.smallFont
            horizontalAlignment: Text.AlignRight
            Layout.preferredWidth: Kirigami.Units.gridUnit * 3
        }
    }

    RowLayout {
        visible: full.hasData && full.showingStatus && full.statusRows.length > 0
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.smallSpacing * 2
        Layout.rightMargin: Kirigami.Units.smallSpacing * 2 + repoScroll.effectiveScrollBarWidth
        Layout.topMargin: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing
        opacity: 0.7

        PC3.Label {
            text: i18n("Repository")
            font: Kirigami.Theme.smallFont
            Layout.fillWidth: true
        }
        PC3.Label {
            text: i18n("Status")
            font: Kirigami.Theme.smallFont
            Layout.preferredWidth: Kirigami.Units.gridUnit * 6
        }
        PC3.Label {
            text: i18n("Stars")
            font: Kirigami.Theme.smallFont
            horizontalAlignment: Text.AlignRight
            Layout.preferredWidth: Kirigami.Units.gridUnit * 2.5
        }
        Item { Layout.preferredWidth: Kirigami.Units.iconSizes.medium }
    }

    // ---- Lists -----------------------------------------------------------------
    PC3.ScrollView {
        id: repoScroll
        visible: full.hasData
        Layout.fillWidth: true
        Layout.fillHeight: true

        ListView {
            id: list
            clip: true
            model: full.showingRepos ? full.repoRows
                 : full.showingStatus ? full.statusRows
                 : full.showingActivity ? root.alerts
                 : (full.hasData ? full.t.referrers : [])
            currentIndex: -1
            // ListView selects row 0 whenever the model changes; only hover should.
            onCountChanged: currentIndex = -1
            highlight: PlasmaExtras.Highlight {}
            highlightMoveDuration: 0
            highlightResizeDuration: 0
            delegate: full.showingRepos ? repoDelegate : full.showingStatus ? statusDelegate
                    : full.showingActivity ? activityDelegate : referrerDelegate

            HoverHandler {
                onHoveredChanged: if (!hovered) list.currentIndex = -1
            }

            PlasmaExtras.PlaceholderMessage {
                anchors.centerIn: parent
                width: parent.width - Kirigami.Units.gridUnit * 2
                visible: full.hasData && list.count === 0
                iconName: full.showingActivity ? "dialog-messages" : "office-chart-bar"
                explanation: full.showingActivity && !Plasmoid.configuration.notifyNew
                    ? i18n("Notifications for new issues and pull requests are turned off in the settings.") : ""
                text: full.showingActivity ? i18n("No new issues or pull requests in the last 30 days")
                    : full.showingRepos
                    ? (root.metric === 1 ? i18n("No clones in this period") : i18n("No views in this period"))
                    : full.showingStatus ? i18n("No repositories")
                    : i18n("No referrers in the last 14 days")
            }
        }
    }

    Component {
        id: repoDelegate

        MouseArea {
            id: repoItem
            required property var modelData
            required property int index

            width: ListView.view.width
            height: repoRow.implicitHeight + Kirigami.Units.smallSpacing * 2
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: ListView.view.currentIndex = index
            onClicked: Qt.openUrlExternally(modelData.url + "/graphs/traffic")

            PC3.ToolTip.text: i18n("Open traffic on GitHub")
            PC3.ToolTip.visible: containsMouse
            PC3.ToolTip.delay: Kirigami.Units.toolTipDelay * 3

            RowLayout {
                id: repoRow
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.smallSpacing * 2
                anchors.rightMargin: Kirigami.Units.smallSpacing * 2
                spacing: Kirigami.Units.smallSpacing

                PC3.Label {
                    text: repoItem.modelData.label ?? ""
                    elide: Text.ElideRight
                    Layout.fillWidth: true
                }
                Kirigami.Icon {
                    visible: repoItem.modelData.private === true
                    source: "object-locked"
                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                }
                Sparkline {
                    barColor: root.barColor
                    values: (root.metric === 1 ? repoItem.modelData.dailyClones : repoItem.modelData.dailyViews) ?? []
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 4
                    Layout.preferredHeight: Kirigami.Units.gridUnit * 0.9
                    Layout.alignment: Qt.AlignVCenter
                }
                PC3.Label {
                    text: Fmt.compact(repoItem.modelData[full.key])
                    horizontalAlignment: Text.AlignRight
                    font.features: { "tnum": 1 }
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 3
                }
                PC3.Label {
                    // "≤": a sum of daily uniques; "–": some days not recorded.
                    text: full.uniquesCell(repoItem.modelData[full.uniqueKey] ?? 0,
                                           repoItem.modelData[full.uniqueKey + "Kind"] ?? "partial")
                    horizontalAlignment: Text.AlignRight
                    opacity: 0.7
                    font.features: { "tnum": 1 }
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 3
                }
            }
        }
    }

    Component {
        id: activityDelegate

        MouseArea {
            id: activityItem
            required property var modelData
            required property int index
            readonly property var item: modelData
            readonly property bool fresh: (item.found || "") > root.seenBefore

            width: ListView.view.width
            height: activityRow.implicitHeight + Kirigami.Units.smallSpacing * 2
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: ListView.view.currentIndex = index
            onClicked: Qt.openUrlExternally(item.url)

            RowLayout {
                id: activityRow
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.smallSpacing * 2
                anchors.rightMargin: Kirigami.Units.smallSpacing * 2
                spacing: Kirigami.Units.smallSpacing * 2

                Kirigami.Icon {
                    source: activityItem.item.kind === "pr" ? "vcs-merge-request" : "dialog-messages"
                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 2
                }
                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true
                    PC3.Label {
                        text: activityItem.item.title ?? ""
                        font.bold: activityItem.fresh
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    PC3.Label {
                        text: i18nc("repository #number · author · time",
                                    "%1 #%2 · %3 · %4",
                                    activityItem.item.name ?? "", activityItem.item.number ?? "",
                                    activityItem.item.author ?? "",
                                    activityItem.item.created ? full.ago(activityItem.item.created) : "")
                        font: Kirigami.Theme.smallFont
                        opacity: 0.7
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
            }
        }
    }

    Component {
        id: statusDelegate

        MouseArea {
            id: statusItem
            required property var modelData
            required property int index
            readonly property var repo: modelData

            width: ListView.view.width
            height: statusRow.implicitHeight + Kirigami.Units.smallSpacing * 2
            hoverEnabled: true
            acceptedButtons: Qt.RightButton
            onEntered: ListView.view.currentIndex = index
            onClicked: menu.popup()

            RowLayout {
                id: statusRow
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.smallSpacing * 2
                anchors.rightMargin: Kirigami.Units.smallSpacing * 2
                spacing: Kirigami.Units.smallSpacing

                PC3.Label {
                    text: statusItem.repo.label ?? ""
                    elide: Text.ElideRight
                    opacity: statusItem.repo.archived === true ? 0.7 : 1
                    Layout.fillWidth: true
                }
                PC3.Label {
                    text: full.statusText(statusItem.repo)
                    font: Kirigami.Theme.smallFont
                    elide: Text.ElideRight
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                }
                PC3.Label {
                    text: Fmt.compact(statusItem.repo.stars ?? 0)
                    horizontalAlignment: Text.AlignRight
                    font.features: { "tnum": 1 }
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 2.5
                }
                Item {
                    Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                    Layout.preferredHeight: Kirigami.Units.iconSizes.medium

                    PC3.ToolButton {
                        anchors.fill: parent
                        visible: root.changingRepo !== statusItem.repo.fullName
                        icon.name: "overflow-menu"
                        display: PC3.AbstractButton.IconOnly
                        text: i18n("Actions for %1", statusItem.repo.label)
                        onClicked: menu.popup(this, 0, height)
                    }
                    PC3.BusyIndicator {
                        anchors.fill: parent
                        visible: root.changingRepo === statusItem.repo.fullName
                        running: visible
                    }
                }
            }

            PC3.Menu {
                id: menu

                PC3.MenuItem {
                    // An archived repository is read-only: unarchive it first.
                    enabled: statusItem.repo.admin === true && statusItem.repo.archived !== true && root.changingRepo === ""
                    icon.name: statusItem.repo.private ? "object-unlocked" : "object-locked"
                    text: statusItem.repo.private ? i18n("Make public…") : i18n("Make private…")
                    onTriggered: full.ask(statusItem.repo, "--set-visibility", statusItem.repo.private ? "public" : "private")
                }
                PC3.MenuItem {
                    enabled: statusItem.repo.admin === true && root.changingRepo === ""
                    icon.name: "archive-insert"
                    text: statusItem.repo.archived ? i18n("Unarchive…") : i18n("Archive…")
                    onTriggered: full.ask(statusItem.repo, "--set-archived", statusItem.repo.archived ? "false" : "true")
                }
                PC3.MenuSeparator {}
                PC3.MenuItem {
                    icon.name: "internet-services"
                    text: i18n("Open on GitHub")
                    onTriggered: Qt.openUrlExternally(statusItem.repo.url)
                }
                PC3.MenuItem {
                    icon.name: "configure"
                    text: i18n("Open settings on GitHub")
                    onTriggered: Qt.openUrlExternally(statusItem.repo.url + "/settings")
                }
            }
        }
    }

    Component {
        id: referrerDelegate

        MouseArea {
            id: refItem
            required property var modelData
            required property int index

            width: ListView.view.width
            height: refRow.implicitHeight + Kirigami.Units.smallSpacing * 2
            hoverEnabled: true
            onEntered: ListView.view.currentIndex = index

            RowLayout {
                id: refRow
                anchors.fill: parent
                anchors.leftMargin: Kirigami.Units.smallSpacing * 2
                anchors.rightMargin: Kirigami.Units.smallSpacing * 2
                spacing: Kirigami.Units.smallSpacing

                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true
                    PC3.Label {
                        text: refItem.modelData.referrer ?? ""
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    PC3.Label {
                        text: (refItem.modelData.repos ?? []).join(", ")
                        font: Kirigami.Theme.smallFont
                        opacity: 0.7
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                }
                PC3.Label {
                    text: Fmt.compact(refItem.modelData.views)
                    horizontalAlignment: Text.AlignRight
                    font.features: { "tnum": 1 }
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 3
                }
                PC3.Label {
                    text: Fmt.compact(refItem.modelData.uniques)
                    horizontalAlignment: Text.AlignRight
                    opacity: 0.7
                    font.features: { "tnum": 1 }
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 3
                }
            }
        }
    }

    // ---- Confirm a status change ------------------------------------------------
    Kirigami.InlineMessage {
        visible: full.pending !== null
        Layout.fillWidth: true
        Layout.margins: Kirigami.Units.smallSpacing
        type: full.pending && full.pending.option === "--set-visibility" ? Kirigami.MessageType.Warning : Kirigami.MessageType.Information
        text: full.pending ? full.pending.text : ""
        actions: [
            Kirigami.Action {
                text: full.pending ? full.pending.confirm : ""
                onTriggered: {
                    const p = full.pending;
                    full.pending = null;
                    root.changeRepo(p.repo, p.option, p.value);
                }
            },
            Kirigami.Action {
                text: i18n("Cancel")
                onTriggered: full.pending = null
            }
        ]
    }

    // ---- Problems only -------------------------------------------------------
    RowLayout {
        visible: full.hasData && (root.changeError !== "" || root.errorText !== "" || root.warnings.length > 0)
        Layout.fillWidth: true
        Layout.margins: Kirigami.Units.smallSpacing
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Icon {
            source: "data-warning"
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: Kirigami.Units.iconSizes.small
        }
        PC3.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font: Kirigami.Theme.smallFont
            text: root.changeError !== ""
                ? i18n("Could not change the repository: %1", root.changeError)
                : root.errorText !== ""
                ? i18n("%1. Showing saved data.", root.errorText)
                : i18np("Could not read 1 repository.", "Could not read %1 repositories.", root.warnings.length)

            HoverHandler { id: problemHover }
            PC3.ToolTip.text: root.warnings.join("\n")
            PC3.ToolTip.visible: problemHover.hovered && root.warnings.length > 0
        }
    }

    // ---- First run: loading or a blocking problem ----------------------------
    Item {
        visible: !full.hasData
        Layout.fillWidth: true
        Layout.fillHeight: true

        PC3.BusyIndicator {
            anchors.centerIn: parent
            visible: root.errorText === ""
            running: visible
        }
        PlasmaExtras.PlaceholderMessage {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.gridUnit * 2
            visible: root.errorText !== ""
            iconName: "data-warning"
            text: i18n("Could not load traffic")
            explanation: root.errorText
            helpfulAction: Kirigami.Action {
                icon.name: "view-refresh"
                text: i18n("Try again")
                onTriggered: root.refresh()
            }
        }
    }
}
