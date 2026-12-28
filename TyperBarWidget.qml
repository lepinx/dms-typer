import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import qs.Modules.Plugins

// Widget surface: bar pill with today's best WPM. Clicking toggles the
// daemon's panel, anchored to the pill. Degrades to icon-only (muted) while
// the daemon is not loaded or there is no result today.
PluginComponent {
    id: root

    readonly property var daemon: PluginService?.pluginDaemonInstances[pluginId] || null

    // Global var published by the daemon on every finished session; 0 until
    // then. Falls back to the persisted stats for restarts.
    property int persistedBest: 0
    readonly property int best: Math.max((bestVar.value || 0), persistedBest)

    Component.onCompleted: loadPersistedBest()
    onPluginServiceChanged: loadPersistedBest()

    Connections {
        target: pluginService
        function onPluginDataChanged(changedId) {
            if (changedId === pluginId)
                root.loadPersistedBest();
        }
    }

    PluginGlobalVar {
        id: bestVar

        varName: "todayBest"
        defaultValue: 0
    }

    function loadPersistedBest() {
        const stats = pluginService?.loadPluginState?.(pluginId, "stats", null);
        let best = 0;
        const day = stats?.days;
        if (day) {
            const d = new Date();
            const key = d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
            const entry = day[key];
            if (entry && entry.best) {
                for (const lang in entry.best) {
                    if (typeof entry.best[lang] === "number" && entry.best[lang] > best)
                        best = entry.best[lang];
                }
            }
        }
        persistedBest = best;
    }

    // Bitwarden idiom: map the pill's bar position and hand it to the daemon
    // so the popout anchors to the pill and closes with the bar widget.
    function prepareAnchor() {
        if (!daemon)
            return;
        const pos = mapToItem(null, 0, 0);
        const screen = parentScreen || Quickshell.screens[0];
        const edge = axis?.edge === "left" ? 2 : axis?.edge === "right" ? 3 : axis?.edge === "bottom" ? 1 : 0;
        const trigger = SettingsData.getPopupTriggerPosition(pos, screen, barThickness, width, barSpacing, edge, barConfig);
        daemon.setAnchor(root, trigger.x, trigger.y, trigger.width, section, screen, edge, barThickness, barSpacing, barConfig);
    }

    pillClickAction: () => {
        if (!daemon)
            return;
        prepareAnchor();
        daemon.toggleAnchored();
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
