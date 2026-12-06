import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami
import "format.js" as Fmt

// One series of daily bars with a hover readout.
Item {
    id: chart

    property var dates: []
    property var values: []
    property var uniques: []
    // Days before this were never fetched; they are drawn as "no data", not zero.
    property string coverageStart: ""
    // (value, unique) => readout text, e.g. "11 views · 10 unique"
    property var describe: (value, unique) => ""
    property color barColor: Kirigami.Theme.highlightColor

    readonly property int hovered: plotMouse.containsMouse && count > 0
        ? Math.min(count - 1, Math.max(0, Math.floor(plotMouse.mouseX / bars.slot)))
        : -1
    readonly property int count: values ? values.length : 0
    readonly property real maxValue: Math.max(1, ...(values || [0]))
    readonly property real gap: count > 45 ? 1 : 2

    implicitHeight: Kirigami.Units.gridUnit * 6

    function recorded(i) {
        return coverageStart === "" || dates[i] >= coverageStart;
    }

    // Top reference line with the period's maximum.
    Rectangle {
        id: maxLine
        anchors { left: plot.left; right: plot.right; top: plot.top }
        height: 1
        color: Kirigami.Theme.textColor
        opacity: 0.1
    }
    PC3.Label {
        anchors { right: plot.right; bottom: maxLine.top }
        text: Fmt.compact(chart.maxValue)
        font: Kirigami.Theme.smallFont
        opacity: 0.6
        visible: chart.count > 0
    }

    Item {
        id: plot
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            topMargin: Kirigami.Units.gridUnit
            bottom: axis.top
            bottomMargin: 2
        }

        // Bars are placed with explicit x/width rather than a Row positioner:
        // a Row derives its implicit size from its children, and while the
        // surrounding layout settles that feedback can loop and freeze plasmashell.
        Item {
            id: bars
            anchors.fill: parent
            readonly property real slot: chart.count > 0 ? Math.max(0, width + chart.gap) / chart.count : 0

            Repeater {
                model: chart.count

                Item {
                    id: slot
                    required property int index
                    readonly property real value: chart.values[index] || 0
                    readonly property bool active: chart.hovered === -1 || chart.hovered === index

                    x: index * bars.slot
                    width: Math.max(0, bars.slot - chart.gap)
                    height: bars.height

                    // Rounded top only: a fully rounded bar whose bottom corners
                    // are clipped off (per-corner radii need Qt 6.7).
                    Item {
                        id: bar
                        readonly property real radius: Math.max(0, Math.min(4, width / 2))
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: slot.value > 0 ? Math.max(2, parent.height * slot.value / chart.maxValue) : 0
                        clip: true
                        opacity: slot.active ? 1 : 0.4

                        Rectangle {
                            width: parent.width
                            height: parent.height + bar.radius
                            radius: bar.radius
                            color: chart.barColor
                        }
                    }

                    // Days before history began: a flat grey stub, not a zero.
                    Rectangle {
                        visible: !chart.recorded(slot.index)
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 2
                        color: Kirigami.Theme.disabledTextColor
                        opacity: 0.6
                    }
                }
            }
        }

        MouseArea {
            id: plotMouse
            anchors.fill: bars
            hoverEnabled: true
        }

        // Hover readout, kept inside the plot so popups never clip it.
        Rectangle {
            id: readout
            visible: chart.hovered >= 0
            readonly property real slotWidth: bars.slot
            // Beside the hovered bar (right if it fits, else left), never over it.
            readonly property real barRight: (chart.hovered + 1) * slotWidth - chart.gap
            readonly property real barLeft: chart.hovered * slotWidth
            readonly property real pad: Kirigami.Units.smallSpacing
            x: barRight + pad + width <= plot.width ? barRight + pad : Math.max(0, barLeft - pad - width)
            y: 0
            width: readoutColumn.implicitWidth + Kirigami.Units.smallSpacing * 2
            height: readoutColumn.implicitHeight + Kirigami.Units.smallSpacing * 2
            radius: Kirigami.Units.cornerRadius
            color: Kirigami.Theme.backgroundColor
            border.color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.2)

            ColumnLayout {
                id: readoutColumn
                anchors.centerIn: parent
                spacing: 0
                PC3.Label {
                    text: chart.hovered >= 0 ? Fmt.formatDay(chart.dates[chart.hovered], "ddd d MMM") : ""
                    font.weight: Font.DemiBold
                    font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                }
                PC3.Label {
                    font: Kirigami.Theme.smallFont
                    text: {
                        const i = chart.hovered;
                        if (i < 0) {
                            return "";
                        }
                        if (!chart.recorded(i)) {
                            return i18n("No data recorded");
                        }
                        return chart.describe(Fmt.compact(chart.values[i]), Fmt.compact(chart.uniques[i] || 0));
                    }
                }
            }
        }
    }

    // Baseline
    Rectangle {
        anchors { left: plot.left; right: plot.right; top: plot.bottom }
        height: 1
        color: Kirigami.Theme.textColor
        opacity: 0.25
    }

    Item {
        id: axis
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: firstDate.implicitHeight

        PC3.Label {
            id: firstDate
            anchors.left: parent.left
            text: chart.count > 0 ? Fmt.formatDay(chart.dates[0], "d MMM") : ""
            font: Kirigami.Theme.smallFont
            opacity: 0.6
        }
        PC3.Label {
            anchors.right: parent.right
            text: chart.count > 0 ? Fmt.formatDay(chart.dates[chart.count - 1], "d MMM") : ""
            font: Kirigami.Theme.smallFont
            opacity: 0.6
        }
    }
}
