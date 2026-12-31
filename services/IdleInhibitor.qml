pragma Singleton

import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQml
import Caelestia.State
import qs.utils

Singleton {
    id: root

    // 0 = off, 1 = prevent sleep (display off/suspend), 2 = also prevent lock
    readonly property int off: 0
    readonly property int preventSleepMode: 1
    readonly property int preventLockAndSleepMode: 2

    property alias mode: idleAdapter.mode
    readonly property bool active: mode > root.off
    readonly property bool preventSleep: mode >= root.preventSleepMode
    readonly property bool preventLock: mode >= root.preventLockAndSleepMode
    // Only the strongest mode uses the real Wayland idle-inhibitor (it can't
    // selectively allow lock while blocking sleep), so weaker modes fall back
    // to modules/IdleMonitors.qml gating individual idle actions instead
    readonly property bool enabled: mode >= root.preventLockAndSleepMode
    readonly property alias enabledSince: idleAdapter.enabledSince

    Binding {
        target: RuntimeState
        property: "inhibitIdle"
        value: root.enabled
    }

    Binding {
        target: RuntimeState
        property: "inhibitingIdleSince"
        value: root.enabledSince.getTime()
    }

    function migrateLegacyEnabled(): void {
        // Older builds persisted a boolean "Keep awake". Migrate it to the strongest mode once,
        // then clear the legacy value so it is never applied again.
        if (idleAdapter.enabled && idleAdapter.mode === root.off) {
            idleAdapter.mode = root.preventLockAndSleepMode;
            idleAdapter.enabled = false;
        }
    }

    onModeChanged: {
        // Reads idleAdapter.mode, not the derived `active`: bindings that depend on mode are not
        // re-evaluated before this handler runs, so `active` here is still the previous mode's
        // value and turning a mode on for the first time never stamped a start time
        if (idleAdapter.mode > root.off)
            idleAdapter.enabledSince = new Date();
    }

    // PersistentProperties only survives a reload, so the mode lives in a real file.
    FileView {
        id: idleStore

        path: `${Paths.state}/idle-inhibitor.json`
        printErrors: false

        // Migration waits for load rather than component completion, since the stored values
        // are only in place once the file has been read. Deferred so the migration's write
        // doesn't race the load operation's own cleanup.
        onLoaded: Qt.callLater(root.migrateLegacyEnabled)
        onAdapterUpdated: writeAdapter()

        JsonAdapter {
            id: idleAdapter

            property int mode: 0
            // Legacy boolean form of `mode`, kept only so an existing `enabled: true` can be migrated
            property bool enabled
            property date enabledSince: new Date(0)
        }
    }

    IdleInhibitor {
        enabled: root.enabled
        window: PanelWindow {
            implicitWidth: 0
            implicitHeight: 0
            color: "transparent"
            mask: Region {}
        }
    }

    IpcHandler {
        function getMode(): int {
            return root.mode;
        }

        function setMode(newMode: int): void {
            root.mode = Math.max(root.off, Math.min(root.preventLockAndSleepMode, newMode));
        }

        function cycle(): void {
            root.mode = (root.mode + 1) % 3;
        }

        function isEnabled(): bool {
            return root.active;
        }

        function toggle(): void {
            root.mode = root.active ? root.off : root.preventLockAndSleepMode;
        }

        function enable(): void {
            root.mode = root.preventLockAndSleepMode;
        }

        function disable(): void {
            root.mode = root.off;
        }

        target: "idleInhibitor"
    }
}
