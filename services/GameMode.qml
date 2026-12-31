pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.State
import qs.utils

// TODO: Niri has no runtime config mutation for animations/shadows/blur/gaps/opacity.
// This entire GameMode implementation is a no-op placeholder.
Singleton {
    id: root

    readonly property bool enabled: RuntimeState.gameMode

    property bool _loaded: false

    function evaluateAutoEnable(): void {
        // TODO: Niri has no runtime config mutation
    }

    function setDynamicConfs(): void {
        // TODO: Niri has no runtime config mutation
    }

    Connections {
        function onGameModeChanged(): void {
            if (root._loaded && gmAdapter.enabled !== RuntimeState.gameMode)
                gmAdapter.enabled = RuntimeState.gameMode;
        }

        target: RuntimeState
    }

    // PersistentProperties only survives a reload, so the toggle lives in a real file.
    FileView {
        id: gmStore

        path: `${Paths.state}/game-mode.json`
        printErrors: false

        onLoaded: {
            root._loaded = true;
            RuntimeState.gameMode = gmAdapter.enabled;
        }
        onLoadFailed: root._loaded = true

        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: gmAdapter

            property bool enabled: false
        }
    }

    IpcHandler {
        function isEnabled(): bool {
            return RuntimeState.gameMode;
        }
        function toggle(): void {
            RuntimeState.gameMode = !RuntimeState.gameMode;
        }
        function enable(): void {
            RuntimeState.gameMode = true;
        }
        function disable(): void {
            RuntimeState.gameMode = false;
        }
        target: "gameMode"
    }
}
