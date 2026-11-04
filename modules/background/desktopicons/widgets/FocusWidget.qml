pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

// Pomodoro-style focus timer: progress ring on the left, controls on the right.
Item {
    id: root

    property var frame
    property var controller

    readonly property bool complete: FocusTimer.remaining <= 0
    readonly property real progress: FocusTimer.durationSecs > 0 ? 1 - FocusTimer.remaining / FocusTimer.durationSecs : 0

    RowLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.large

        CircularProgress {
            Layout.alignment: Qt.AlignVCenter
            implicitSize: Math.max(56, Math.min(root.height, 104))
            strokeWidth: 7
            value: root.progress
            fgColour: root.complete ? Colours.palette.m3tertiary : Colours.palette.m3primary
            bgColour: Colours.palette.m3surfaceContainerHighest

            Behavior on clampedVal {
                Anim {}
            }

            StyledText {
                anchors.centerIn: parent
                text: FocusTimer.display
                color: Colours.palette.m3onSurface
                font: Tokens.font.clock.size(Tokens.font.title.medium.pointSize).weight(Font.Bold).build()
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            spacing: Tokens.spacing.small

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: root.complete ? Tr.tr("Session complete") : FocusTimer.running ? Tr.tr("Focusing") : Tr.tr("Ready")
                color: root.complete ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.medium
            }

            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: Tokens.spacing.extraSmall

                IconButton {
                    type: IconButton.Text
                    icon: "remove"
                    font: Tokens.font.icon.small
                    disabled: FocusTimer.running || FocusTimer.durationSecs <= 60
                    onClicked: FocusTimer.adjust(-5)
                }

                IconButton {
                    type: IconButton.Tonal
                    icon: FocusTimer.running ? "pause" : "play_arrow"
                    onClicked: FocusTimer.toggle()
                }

                IconButton {
                    type: IconButton.Text
                    icon: "restart_alt"
                    font: Tokens.font.icon.small
                    onClicked: FocusTimer.reset()
                }

                IconButton {
                    type: IconButton.Text
                    icon: "add"
                    font: Tokens.font.icon.small
                    disabled: FocusTimer.running
                    onClicked: FocusTimer.adjust(5)
                }
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                text: Tr.tr("%1 min session").arg(Math.round(FocusTimer.durationSecs / 60))
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
            }
        }
    }
}