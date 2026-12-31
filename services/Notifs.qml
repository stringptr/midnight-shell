pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import Caelestia.State
import qs.components.misc
import qs.services
import qs.utils

Singleton {
    id: root

    property list<NotifData> list: []
    // What is left in the notification centre: everything still open that is also meant to be
    // kept. Notifications a source rule discards or silences live only as long as their popup
    readonly property list<NotifData> notClosed: list.filter(n => !n.closed && n.keep)
    readonly property list<NotifData> popups: list.filter(n => n.popup)


    property bool loaded

    function hasFullscreen(): bool {
        return Compositor.windows.some(t => t.fullscreen) ?? false;
    }

    // Whether replaced notifications from this app are kept as separate messages
    function keepsHistory(appName: string): bool {
        if (!appName || !GlobalConfig.notifs.keepChatHistory)
            return false;
        const name = appName.toLowerCase();
        return GlobalConfig.notifs.chatApps.some(app => app && name.includes(app.toLowerCase()));
    }

    // Called when a chat app replaces `live` with a new message. Keeps the previous message as its
    // own (non-popup) notification just below it, and moves `live` to the top since it now holds
    // the newest message.
    function keepReplaced(live: NotifData, previous: var): void {
        const kept = notifComp.createObject(root, Object.assign({
                keep: root.sourceAction(previous.appName) === NotifSourceAction.Allow
            }, previous));
        const rest = root.list.filter(n => n !== live);
        root.list = [live, kept, ...rest];
    }

    // Matched case-insensitively by substring, the same way keepsHistory() matches chatApps - an
    // app listed here never pops up, regardless of do not disturb
    function isSilenced(appName: string): bool {
        if (!appName)
            return false;
        const name = appName.toLowerCase();
        return GlobalConfig.notifs.silencedApps.some(app => app && name.includes(app.toLowerCase()));
    }

    // What a notification source rule says to do with this app, from the notification sources page
    // in settings. The first rule whose source is a case-insensitive substring of the app name
    // wins, and anything unmatched is allowed.
    function sourceAction(appName: string): int {
        if (!appName)
            return NotifSourceAction.Allow;

        const name = appName.toLowerCase();
        const rule = GlobalConfig.notifs.sourceRules.values.find(r => r.match && name.includes(r.match.toLowerCase()));
        return rule ? rule.action : NotifSourceAction.Allow;
    }

    // Silenced sources never pop up, so ask this rather than shouldShowPopup() wherever a popup is
    // about to be shown - a chat app replacing its notification asks for one of its own
    function canPopup(appName: string): bool {
        return root.sourceAction(appName) !== NotifSourceAction.Silence && root.shouldShowPopup(appName);
    }

    function shouldShowPopup(appName = ""): bool {
        if (PersistentState.doNotDisturb || ShellState.anySidebarOpen())
            return false;
        if (GlobalConfig.notifs.fullscreen === NotifsFullscreen.Off && hasFullscreen())
            return false;
        if (root.isSilenced(appName))
            return false;
        return true;
    }

    function clear(): void {
        const toClose = [];
        for (let i = 0; i < root.list.length; i++)
            toClose.push(root.list[i]);
        for (let i = 0; i < toClose.length; i++)
            toClose[i].close();
    }

    function addCustomNotification(summary: string, body: string, appIcon: string, actions: list<var>, expanded: bool): NotifData {
        // Internal shell prompts are not subject to user source rules
        const notif = notifComp.createObject(root, {
            popup: root.shouldShowPopup(),
            keep: true,
            resident: true,
            summary: summary,
            body: body,
            appIcon: appIcon,
            appName: "Quick Share",
            actions: actions,
            forceExpand: expanded ? true : false
        });
        root.list = [notif, ...root.list];
        return notif;
    }


    onListChanged: {
        if (loaded)
            saveTimer.restart();
    }

    Connections {
        function onDoNotDisturbChanged(): void {
            if (!GlobalConfig.utilities.toasts.dndChanged)
                return;

            if (PersistentState.doNotDisturb)
                Toaster.toast(Tr.tr("Do not disturb enabled"), Tr.tr("Popup notifications are now disabled"), "do_not_disturb_on");
            else
                Toaster.toast(Tr.tr("Do not disturb disabled"), Tr.tr("Popup notifications are now enabled"), "do_not_disturb_off");
        }

        target: PersistentState
    }

    Timer {
        id: saveTimer

        interval: 1000
        onTriggered: storage.setText(JSON.stringify(root.notClosed.map(n => ({
                    time: n.time,
                    id: n.id,
                    summary: n.summary,
                    body: n.body,
                    appIcon: n.appIcon,
                    appName: n.appName,
                    image: n.image,
                    expireTimeout: n.expireTimeout,
                    urgency: n.urgency,
                    resident: n.resident,
                    hasActionIcons: n.hasActionIcons,
                    actions: n.actions
                }))))
    }


    NotificationServer {
        id: server

        keepOnReload: false
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        imageSupported: true
        persistenceSupported: true

        onNotification: notif => {
            notif.tracked = true;

            const action = root.sourceAction(notif.appName);
            const comp = notifComp.createObject(root, {
                popup: action !== NotifSourceAction.Silence && root.shouldShowPopup(notif.appName),
                keep: action === NotifSourceAction.Allow,
                notification: notif
            });
            root.list = [comp, ...root.list];

            if (!PersistentState.doNotDisturb && action !== NotifSourceAction.Silence && !root.isSilenced(notif.appName) && notif.appName !== "caelestia-cli" && !GlobalConfig.audio.sounds.disabledNotifApps.includes(notif.appName))
                Audio.playNotification();
        }
    }

    FileView {
        id: storage

        printErrors: false
        path: `${Paths.state}/notifs.json`
        onLoaded: {
            const data = JSON.parse(text());
            for (const notif of data) {
                const properties = Object.assign({}, notif);

                // Backwards compatibility for old notifications
                if (properties.notificationId === undefined && properties.id !== undefined)
                    properties.notificationId = properties.id;

                delete properties.id;
                root.list.push(notifComp.createObject(root, properties));
            }
            root.list.sort((a, b) => b.time - a.time);
            root.loaded = true;
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.loaded = true;
                Qt.callLater(() => setText("[]"));
            }
        }
    }

    // qmllint disable unresolved-type
    // CustomShortcut {
    //     // qmllint enable unresolved-type
    //     name: "clearNotifs"
    //     description: "Clear all notifications"
    //     onPressed: root.clear()
    // }

    IpcHandler {
        function clear(): void {
            root.clear();
        }

        function isDndEnabled(): bool {
            return PersistentState.doNotDisturb;
        }

        function toggleDnd(): void {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }

        function enableDnd(): void {
            PersistentState.doNotDisturb = true;
        }

        function disableDnd(): void {
            PersistentState.doNotDisturb = false;
        }

        target: "notifs"
    }

    Component {
        id: notifComp

        NotifData {}
    }
}
