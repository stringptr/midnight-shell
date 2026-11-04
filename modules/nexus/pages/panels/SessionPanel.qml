pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.nexus.common

// What the session menu offers, top to bottom. Midnight stores the enabled
// actions as `buttonOrder`, so this page edits that list in place: every
// built-in action is shown, disabled ones included, and the order is written
// back whenever a row is moved, switched off or removed. Custom buttons defined
// in the config's icons/commands objects still append after these, as before.
PageBase {
    id: root

    readonly property var builtinEntries: ({
            lock: Tr.tr("Lock"),
            logout: Tr.tr("Log out"),
            shutdown: Tr.tr("Shut down"),
            sleep: Tr.tr("Sleep"),
            hibernate: Tr.tr("Hibernate"),
            reboot: Tr.tr("Reboot")
        })
    readonly property var builtinOrder: Object.keys(root.builtinEntries)

    // Local working copy of the list editor. Rebuilt from `buttonOrder` when the
    // page opens, so the enabled actions lead and the rest follow switched off.
    property var entries: []

    function seed(): void {
        const out = [];
        // Keep the order as configured, including any custom keys. Custom
        // actions are appended by the config when they are not listed here.
        for (const id of GlobalConfig.session.buttonOrder) {
            if (!out.some(e => e.id === id))
                out.push({
                    id: id,
                    enabled: true
                });
        }
        // Built-ins that are not enabled are shown switched off at the end so
        // they can be switched back on without editing the config file.
        for (const id of root.builtinOrder) {
            if (!out.some(e => e.id === id))
                out.push({
                    id: id,
                    enabled: false
                });
        }
        root.entries = out;
    }

    function commit(): void {
        const order = root.entries.filter(e => e.enabled).map(e => e.id);
        if (order.join("\n") === GlobalConfig.session.buttonOrder.join("\n"))
            return;
        GlobalConfig.session.buttonOrder = order;
        GlobalConfig.save();
    }

    Component.onCompleted: root.seed()

    title: Tr.tr("Session menu")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Actions")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.rightMargin: Tokens.padding.small
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("What the menu offers, top to bottom, and in what order. Switch one off to keep it from showing.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        ListEditor {
            function labelFor(item: var): string {
                return root.builtinEntries[item.id] ?? item.id;
            }

            function toggledFor(item: var): bool {
                return item.enabled;
            }

            z: 1
            first: true
            values: root.entries
            onItemMoved: (from, to) => {
                const next = root.entries.slice();
                const moved = next.splice(from, 1)[0];
                next.splice(to, 0, moved);
                root.entries = next;
                root.commit();
            }
            onItemRemoved: index => {
                const next = root.entries.slice();
                next.splice(index, 1);
                root.entries = next;
                root.commit();
            }
            onItemToggled: (index, checked) => {
                const next = root.entries.slice();
                next[index] = Object.assign({}, next[index], {
                    enabled: checked
                });
                root.entries = next;
                root.commit();
            }
        }

        DialogSelectButton {
            id: addItemContainer

            rootParent: root.flickable
            icon: "add"
            label: Tr.tr("Add entry")
            header: Tr.tr("Add new entry")
            acceptLabel: Tr.trCtx("Add", "button")

            model: root.builtinOrder.map(k => ({
                        id: k,
                        label: root.builtinEntries[k]
                    }))

            onAccepted: {
                if (!selectedItem)
                    return;

                // selectedItem is the key string from keyFor(), not the model
                // object. Re-enable an existing switched-off row rather than
                // adding a duplicate, and append a fresh enabled row otherwise.
                const index = root.entries.findIndex(e => e.id === selectedItem);
                const next = root.entries.slice();
                if (index >= 0)
                    next[index] = Object.assign({}, next[index], {
                        enabled: true
                    });
                else
                    next.push({
                        id: selectedItem,
                        enabled: true
                    });
                root.entries = next;
                root.commit();
            }
        }

        SectionHeader {
            text: Tr.tr("Behaviour")
        }

        ToggleRow {
            first: true
            Layout.fillWidth: true
            text: Tr.tr("Vim keybinds")
            subtext: Tr.tr("Move between the actions with Ctrl+J/K or Ctrl+N/P")
            checked: GlobalConfig.session.vimKeybinds
            onToggled: {
                GlobalConfig.session.vimKeybinds = checked;
                GlobalConfig.save();
            }
        }

        ToggleRow {
            Layout.fillWidth: true
            text: Tr.tr("Keep alive")
            subtext: Tr.tr("Leave the session menu running while it is hidden")
            checked: GlobalConfig.session.keepAlive
            onToggled: {
                GlobalConfig.session.keepAlive = checked;
                GlobalConfig.save();
            }
        }

        StepperRow {
            Layout.fillWidth: true
            label: Tr.tr("Drag threshold")
            subtext: Tr.tr("Pixels the menu must be dragged before it starts following")
            value: GlobalConfig.session.dragThreshold
            from: 0
            to: 200
            stepSize: 5
            onMoved: value => {
                GlobalConfig.session.dragThreshold = value;
                GlobalConfig.save();
            }
        }

        ToggleRow {
            last: true
            Layout.fillWidth: true
            text: Tr.tr("Enabled")
            subtext: Tr.tr("Show the session menu at all")
            checked: GlobalConfig.session.enabled
            onToggled: {
                GlobalConfig.session.enabled = checked;
                GlobalConfig.save();
            }
        }
    }
}