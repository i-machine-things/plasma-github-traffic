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
        visible: full.hasData && (full.showingRepos ? full.repoRows.length > 0 : full.t.referrers.length > 0)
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

    // ---- Lists -----------------------------------------------------------------
    PC3.ScrollView {
        id: repoScroll
        visible: full.hasData
        Layout.fillWidth: true
        Layout.fillHeight: true

        ListView {
            id: list
            clip: true
            model: full.showingRepos ? full.repoRows : (full.hasData ? full.t.referrers : [])
            currentIndex: -1
            // ListView selects row 0 whenever the model changes; only hover should.
            onCountChanged: currentIndex = -1
            highlight: PlasmaExtras.Highlight {}
            highlightMoveDuration: 0
            highlightResizeDuration: 0
            delegate: full.showingRepos ? repoDelegate : referrerDelegate

            HoverHandler {
                onHoveredChanged: if (!hovered) list.currentIndex = -1
            }

            PlasmaExtras.PlaceholderMessage {
                anchors.centerIn: parent
                width: parent.width - Kirigami.Units.gridUnit * 2
                visible: full.hasData && list.count === 0
                iconName: "office-chart-bar"
                text: full.showingRepos
                    ? (root.metric === 1 ? i18n("No clones in this period") : i18n("No views in this period"))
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

    // ---- Problems only -------------------------------------------------------
    RowLayout {
        visible: full.hasData && (root.errorText !== "" || root.warnings.length > 0)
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
            text: root.errorText !== ""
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
