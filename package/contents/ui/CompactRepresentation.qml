import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami
import "format.js" as Fmt

MouseArea {
    id: compact

    readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
    readonly property bool showCount: !vertical && root.traffic !== null && root.traffic.totals !== undefined

    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    onClicked: mouse => {
        if (mouse.button === Qt.MiddleButton) {
            root.refresh();
        } else {
            root.expanded = !root.expanded;
        }
    }

    Layout.minimumWidth: vertical ? 0 : row.implicitWidth
    Layout.preferredWidth: Layout.minimumWidth

    RowLayout {
        id: row
        anchors.fill: parent
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Icon {
            Layout.fillHeight: true
            Layout.fillWidth: compact.vertical
            // Sized from the panel thickness, never from the widget's own width.
            Layout.preferredWidth: compact.vertical ? -1 : compact.height
            Layout.preferredHeight: compact.vertical ? compact.width : -1
            // Bundled so it shows with any icon theme.
            source: Qt.resolvedUrl("../images/traffic.svg")
            active: compact.containsMouse
            // Monochrome icon drawn in the theme's text colour, so it shows on
            // light and dark panels whatever the icon theme does.
            isMask: true
            color: Kirigami.Theme.textColor

            // Alerts not yet seen in the Activity tab.
            Rectangle {
                visible: root.unseen > 0 && root.errorText === ""
                anchors.right: parent.right
                anchors.top: parent.top
                width: Math.max(height, badgeText.implicitWidth + 4)
                height: Math.max(8, Math.round(parent.height * 0.5))
                radius: height / 2
                color: Kirigami.Theme.highlightColor

                PC3.Label {
                    id: badgeText
                    anchors.centerIn: parent
                    text: root.unseen > 9 ? "9+" : root.unseen
                    color: Kirigami.Theme.highlightedTextColor
                    font.pixelSize: Math.max(7, parent.height * 0.75)
                    font.bold: true
                }
            }

            Kirigami.Icon {
                visible: root.errorText !== ""
                source: "data-warning"
                width: parent.width / 2
                height: width
                anchors.right: parent.right
                anchors.bottom: parent.bottom
            }
        }

        PC3.Label {
            visible: compact.showCount
            text: compact.showCount ? Fmt.compact(root.traffic.totals.views) : ""
            Layout.fillHeight: true
            verticalAlignment: Text.AlignVCenter
            font.features: { "tnum": 1 }
        }
    }
}
