import QtQuick
import org.kde.kirigami as Kirigami

// Tiny per-row daily bars, scaled to the row's own peak (shape, not size).
//
// Bars are placed with explicit x/width rather than a Row positioner: a Row
// derives its implicit size from its children, and inside a RowLayout that
// feedback can loop forever while the layout settles, freezing plasmashell.
Item {
    id: spark

    property var values: []
    property color barColor: Kirigami.Theme.highlightColor

    readonly property int count: values ? values.length : 0
    readonly property real maxValue: Math.max(1, ...(values || [0]))
    readonly property real gap: count > 30 ? 0 : 1
    readonly property real slot: count > 0 ? Math.max(0, width + gap) / count : 0

    Repeater {
        model: spark.count
        Rectangle {
            required property int index
            readonly property real value: spark.values[index] || 0
            x: index * spark.slot
            width: Math.max(0, spark.slot - spark.gap)
            height: value > 0 ? Math.max(1, spark.height * value / spark.maxValue) : 0
            y: spark.height - height
            color: spark.barColor
        }
    }
}
