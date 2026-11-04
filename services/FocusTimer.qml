pragma Singleton

import QtQuick
import Quickshell

// The desktop focus timer's state. It lives here rather than in the card so the
// countdown keeps going while the card is unloaded (the desktop widgets are
// removed entirely while windows cover the wallpaper).
Singleton {
    id: root

    property int durationSecs: 25 * 60
    property int remaining: durationSecs
    property bool running: false

    readonly property string display: {
        const m = Math.floor(root.remaining / 60);
        const s = root.remaining % 60;
        return `${m.toString().padStart(2, "0")}:${s.toString().padStart(2, "0")}`;
    }

    function toggle(): void {
        if (root.remaining <= 0)
            root.remaining = root.durationSecs;
        root.running = !root.running;
    }

    function reset(): void {
        root.running = false;
        root.remaining = root.durationSecs;
    }

    function adjust(mins: int): void {
        if (root.running)
            return;
        root.durationSecs = Math.max(60, root.durationSecs + mins * 60);
        root.remaining = root.durationSecs;
    }

    // Only ticks while a session is actually running
    Timer {
        interval: 1000
        repeat: true
        running: root.running
        onTriggered: {
            root.remaining--;
            if (root.remaining <= 0)
                root.running = false;
        }
    }
}