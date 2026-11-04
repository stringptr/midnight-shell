pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Quickshell.Io
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.services
import qs.utils

// A neofetch-style summary of the machine, in the same voice as the lock
// screen's. The compact variant keeps the four lines that say what the machine
// is; the large one adds the rest and the terminal palette.
Item {
    id: root

    property var frame
    property var controller

    property int packageCount

    readonly property bool compact: root.frame?.variant === "compact"
    readonly property var rows: {
        const list = [{
                label: Tr.tr("OS"),
                value: SysInfo.osPrettyName || SysInfo.osName
            }, {
                label: Tr.tr("Kernel"),
                value: SysInfo.kernel
            }, {
                label: Tr.tr("Uptime"),
                value: SysInfo.uptimeShort
            }, {
                label: Tr.tr("Packages"),
                value: root.packageCount > 0 ? Tr.tr("%1 (pacman)").arg(root.packageCount) : ""
            }, {
                label: Tr.tr("Shell"),
                value: SysInfo.shell
            }, {
                label: Tr.tr("WM"),
                value: SysInfo.wm
            }, {
                label: Tr.tr("CPU"),
                value: Cpu.name
            }, {
                label: Tr.tr("GPU"),
                value: Gpu.name
            }, {
                label: Tr.tr("Memory"),
                value: Units.formatKibUsage(Memory.used, Memory.total)
            }];
        const essentials = [Tr.tr("OS"), Tr.tr("Kernel"), Tr.tr("Uptime"), Tr.tr("Memory")];
        return list.filter(r => r.value && (!root.compact || essentials.includes(r.label)));
    }
    readonly property int labelChars: root.rows.reduce((n, r) => Math.max(n, r.label.length), 0)

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            StyledText {
                text: ">"
                color: Colours.palette.m3primary
                font: Tokens.font.mono.builders.small.weight(Font.DemiBold).build()
            }

            StyledText {
                Layout.fillWidth: true
                text: "caelestiafetch"
                elide: Text.ElideRight
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.mono.small
            }
        }

        StyledText {
            Layout.fillWidth: true
            text: `${SysInfo.user}@${SysInfo.hostname}`
            elide: Text.ElideRight
            color: Colours.palette.m3primary
            font: Tokens.font.mono.builders.small.weight(Font.DemiBold).build()
        }

        StyledRect {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.extraSmall
            Layout.bottomMargin: Tokens.spacing.extraSmall
            implicitHeight: 1
            color: Colours.palette.m3outlineVariant
        }

        Repeater {
            model: root.rows

            RowLayout {
                id: infoRow

                required property var modelData

                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    text: infoRow.modelData.label + " ".repeat(root.labelChars - infoRow.modelData.label.length)
                    color: Colours.palette.m3primary
                    font: Tokens.font.mono.small
                }

                StyledText {
                    Layout.fillWidth: true
                    text: infoRow.modelData.value
                    elide: Text.ElideRight
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.mono.small
                }
            }
        }

        Item {
            Layout.fillHeight: true
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            visible: !root.compact
            spacing: Tokens.spacing.extraSmall

            Repeater {
                model: 8

                StyledRect {
                    required property int index

                    Layout.fillWidth: true
                    Layout.preferredHeight: 6
                    radius: Tokens.rounding.full
                    color: Colours.palette[`term${index}`]
                }
            }
        }
    }

    Process {
        running: true
        command: ["sh", "-c", "pacman -Qq 2>/dev/null | wc -l"]

        stdout: StdioCollector {
            onStreamFinished: root.packageCount = parseInt(text) || 0
        }
    }
}