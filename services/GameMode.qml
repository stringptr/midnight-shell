pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.services
import qs.utils

// TODO: Niri has no runtime config mutation for animations/shadows/blur/gaps/opacity.
// This entire GameMode implementation is a no-op placeholder.
Singleton {
    id: root

    property alias enabled: gmAdapter.enabled

    property bool _autoEnabled: false

    function evaluateAutoEnable(): void {
        // TODO: Niri has no runtime config mutation
    }

    function setDynamicConfs(): void {
        // TODO: Niri has no runtime config mutation
    }

    // PersistentProperties only survives a reload, so the toggle lives in a real file.
    FileView {
        id: gmStore

        path: `${Paths.state}/game-mode.json`
        printErrors: false

        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: gmAdapter

            property bool enabled: false
        }
    }

    IpcHandler {
        function isEnabled(): bool {
            return root.enabled;
        }
        function toggle(): void {
            root.enabled = !root.enabled;
        }
        function enable(): void {
            root.enabled = true;
        }
        function disable(): void {
            root.enabled = false;
        }
        target: "gameMode"
    }
}
