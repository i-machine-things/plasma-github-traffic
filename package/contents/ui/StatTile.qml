import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami
import "format.js" as Fmt

// Label, headline number, and one line of detail. The change line carries an
// arrow as well as a colour, so direction never relies on colour alone.
ColumnLayout {
    id: tile

    property string label
    property var value: null
    property string detail
    // Percentage change vs `previous` (views, clones)...
    property var previous: null
    // ...or an absolute change (stars).
    property var change: null
    property string changeTooltip

    readonly property var percent: Fmt.percentChange(value, previous)
    readonly property var direction: percent !== null ? percent : change
    readonly property string changeText: {
        if (percent !== null) {
            return percent === Infinity ? i18n("▲ new")
                                        : Fmt.arrow(percent) + " " + Math.abs(Math.round(percent)) + "%";
        }
        if (change !== null && change !== undefined) {
            return (change > 0 ? "+" : "") + change;
        }
        return "";
    }

    spacing: 0

    PC3.Label {
        text: tile.label
        opacity: 0.75
        font: Kirigami.Theme.smallFont
    }

    PC3.Label {
        text: Fmt.compact(tile.value)
        font.pixelSize: Kirigami.Theme.defaultFont.pixelSize * 1.9
        font.weight: Font.DemiBold
        font.features: { "tnum": 1 }
    }

    RowLayout {
        spacing: Kirigami.Units.smallSpacing
        Layout.fillWidth: true

        PC3.Label {
            visible: tile.detail !== ""
            text: tile.detail
            opacity: 0.75
            font: Kirigami.Theme.smallFont
            elide: Text.ElideRight
            Layout.fillWidth: tile.changeText === ""
        }

        PC3.Label {
            visible: tile.changeText !== ""
            text: tile.changeText
            font: Kirigami.Theme.smallFont
            color: tile.direction > 0 ? Kirigami.Theme.positiveTextColor
                 : tile.direction < 0 ? Kirigami.Theme.negativeTextColor
                 : Kirigami.Theme.disabledTextColor
            Layout.fillWidth: true
            elide: Text.ElideRight

            HoverHandler { id: changeHover }
            PC3.ToolTip.text: tile.changeTooltip
            PC3.ToolTip.visible: changeHover.hovered && tile.changeTooltip !== ""
            PC3.ToolTip.delay: Kirigami.Units.toolTipDelay
        }
    }
}
