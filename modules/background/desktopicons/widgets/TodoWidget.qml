pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

// The open tasks from the shared to-do store, either the next few or just
// today's, with a quick-add field so the card is usable on its own.
Item {
    id: root

    property var frame
    property var controller

    readonly property string mode: root.frame?.variant === "today" ? "today" : "upcoming"

    readonly property var shown: {
        void Todo.revision;
        const today = new Date().toDateString();
        const open = Todo.tasks.filter(t => !t.done);
        const list = root.mode === "today" ? open.filter(t => t.deadline && new Date(t.deadline).toDateString() === today) : open;
        // Soonest deadline first, then the ones with none in the order they were added
        return [...list].sort((a, b) => {
            const da = a.deadline ? new Date(a.deadline).getTime() : Number.POSITIVE_INFINITY;
            const db = b.deadline ? new Date(b.deadline).getTime() : Number.POSITIVE_INFINITY;
            return da - db;
        }).slice(0, 6);
    }

    function deadlineText(task: var): string {
        if (!task.deadline)
            return "";
        const d = new Date(task.deadline);
        if (isNaN(d.getTime()))
            return "";
        return d.toDateString() === new Date().toDateString() ? Tr.tr("Today") : Qt.formatDate(d, "d MMM");
    }

    function submit(): void {
        const text = input.text;
        if (text.trim() === "")
            return;
        Todo.addTask(text, Todo.defaultListId);
        input.text = "";
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.extraSmall

        StyledText {
            Layout.fillWidth: true
            visible: root.shown.length === 0
            wrapMode: Text.Wrap
            text: root.mode === "today" ? Tr.tr("Nothing due today") : Tr.tr("Nothing to do")
            color: Colours.palette.m3outline
            font: Tokens.font.label.medium
        }

        Repeater {
            model: root.shown

            RowLayout {
                id: taskRow

                required property var modelData

                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                Item {
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "radio_button_unchecked"
                        color: Colours.palette.m3outline
                        fontStyle: Tokens.font.icon.small
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Todo.toggleDone(taskRow.modelData.id)
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    text: taskRow.modelData.text
                    elide: Text.ElideRight
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.body.small
                }

                StyledText {
                    visible: text !== ""
                    text: root.deadlineText(taskRow.modelData)
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }
            }
        }

        Item {
            Layout.fillHeight: true
        }

        StyledTextField {
            id: input

            Layout.fillWidth: true
            type: StyledTextField.Filled
            placeholderText: Tr.tr("Add a task...")
            trailingIconButton: "add"
            verticalPadding: Tokens.padding.small
            horizontalPadding: Tokens.padding.medium
            font: Tokens.font.body.small
            onAccepted: root.submit()
            onTrailingIconClicked: root.submit()
            Keys.onEscapePressed: root.controller?.grabKeyboard()
        }
    }
}