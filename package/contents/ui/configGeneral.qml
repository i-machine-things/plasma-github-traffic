import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    id: page

    property alias cfg_repos: reposField.text
    property alias cfg_includeForks: forksBox.checked
    property int cfg_days
    property alias cfg_refreshMinutes: refreshBox.value
    property alias cfg_hideInactive: hideInactiveBox.checked
    property alias cfg_notifyNew: notifyBox.checked
    property alias cfg_alertMinutes: alertBox.value

    property string cfg_reposDefault
    property bool cfg_includeForksDefault
    property int cfg_daysDefault
    property int cfg_refreshMinutesDefault
    property bool cfg_hideInactiveDefault
    property bool cfg_notifyNewDefault
    property int cfg_alertMinutesDefault

    readonly property var periods: [7, 14, 30, 90]

    Kirigami.FormLayout {
        QQC2.TextField {
            id: reposField
            Kirigami.FormData.label: i18n("Repositories:")
            placeholderText: i18n("All repositories you own")
            Layout.fillWidth: true
        }
        QQC2.Label {
            text: i18n("Comma-separated: owner/repo or owner/*")
            font: Kirigami.Theme.smallFont
            opacity: 0.7
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
        QQC2.CheckBox {
            id: forksBox
            text: i18n("Include forks")
        }

        Item { Kirigami.FormData.isSection: true }

        QQC2.ComboBox {
            id: periodBox
            Kirigami.FormData.label: i18n("Period:")
            model: page.periods.map(d => i18np("Last day", "Last %1 days", d))
            currentIndex: Math.max(0, page.periods.indexOf(page.cfg_days))
            onActivated: index => page.cfg_days = page.periods[index]
        }
        QQC2.SpinBox {
            id: refreshBox
            Kirigami.FormData.label: i18n("Refresh every:")
            from: 10
            to: 720
            stepSize: 10
            textFromValue: (value, locale) => i18np("%1 minute", "%1 minutes", value)
            valueFromText: (text, locale) => parseInt(text) || 30
        }
        QQC2.CheckBox {
            id: hideInactiveBox
            Kirigami.FormData.label: i18n("List:")
            text: i18n("Hide repositories with no traffic")
        }
        QQC2.CheckBox {
            id: notifyBox
            Kirigami.FormData.label: i18n("Notifications:")
            text: i18n("New issues and pull requests by others")
        }
        QQC2.SpinBox {
            id: alertBox
            Kirigami.FormData.label: i18n("Check for them every:")
            enabled: notifyBox.checked
            from: 2
            to: 60
            textFromValue: (value, locale) => i18np("%1 minute", "%1 minutes", value)
            valueFromText: (text, locale) => parseInt(text) || 5
        }
    }
}
