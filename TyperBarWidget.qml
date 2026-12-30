import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import qs.Modules.Plugins

// Widget surface: bar pill with today's best WPM. Clicking toggles the
// daemon's panel, centred like the keybind open. Degrades to icon-only (muted)
// while the daemon is not loaded or there is no result today.
PluginComponent {
    id: root

    readonly property var daemon: PluginService?.pluginDaemonInstances[pluginId] || null

    PluginGlobalVar {
        id: bestVar

        varName: "todayBest"
        defaultValue: 0
    }

    // Published by the daemon: the stored value on load, every finished
    // session, and 0 again when the day rolls over.
    readonly property int best: bestVar.value || 0

    pillClickAction: () => {
        if (daemon)
            daemon.togglePanel();
    }

    horizontalBarPill: Component {
        StyledRect {
            width: pillRow.implicitWidth + Theme.spacingM * 2
            height: parent.widgetThickness
            radius: Theme.cornerRadius
            color: Theme.surfaceContainerHigh
            opacity: root.best > 0 ? 1.0 : 0.5

            Row {
                id: pillRow

                anchors.centerIn: parent
                spacing: Theme.spacingXS

                DIcon {
                    name: "keyboard"
                    size: root.iconSize
                    color: Theme.widgetIconColor
                    anchors.verticalCenter: parent.verticalCenter
                }

                StyledText {
                    visible: root.best > 0
                    text: root.best + " wpm"
                    color: Theme.widgetTextColor
                    font.pixelSize: root.textSize
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }

    verticalBarPill: Component {
        StyledRect {
            width: parent.widgetThickness
            height: pillColumn.implicitHeight + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Theme.surfaceContainerHigh
            opacity: root.best > 0 ? 1.0 : 0.5

            Column {
                id: pillColumn

                anchors.centerIn: parent
                spacing: Theme.spacingXS

                DIcon {
                    name: "keyboard"
                    size: root.iconSize
                    color: Theme.widgetIconColor
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                StyledText {
                    visible: root.best > 0
                    text: String(root.best)
                    color: Theme.widgetTextColor
                    font.pixelSize: Theme.fontSizeSmall
                    rotation: 90
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }
        }
    }
}
