import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins

PluginSettings {
    pluginId: "typer"

    SelectionSetting {
        settingKey: "language"
        label: "Word language"
        description: "Language for new sessions: English or Spanish. The panel selector overrides it per session."
        options: [
            {
                label: "English",
                value: "en"
            },
            {
                label: "Español",
                value: "es"
            }
        ]
        defaultValue: "en"
    }

    SelectionSetting {
        settingKey: "mode"
        label: "Session mode"
        description: "Default session mode: against the clock or a fixed word count. The panel selector overrides it per session."
        options: [
            {
                label: "Time",
                value: "time"
            },
            {
                label: "Words",
                value: "words"
            }
        ]
        defaultValue: "time"
    }
}
