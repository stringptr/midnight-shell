pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Quickshell.Services.UPower
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.services

// Battery charge, state, rate and time remaining on a laptop; the GPU's power
// draw on a desktop.
Item {
    id: root

    property var frame
    property var controller

    readonly property var dev: UPower.displayDevice
    readonly property bool laptop: dev?.isLaptopBattery ?? false
    readonly property real pct: dev?.percentage ?? 0
    readonly property bool full: dev?.state === UPowerDeviceState.FullyCharged
    readonly property bool charging: dev?.state === UPowerDeviceState.Charging || root.full
    readonly property real rate: Math.abs(dev?.changeRate ?? 0)
    readonly property real seconds: root.charging ? (dev?.timeToFull ?? 0) : (dev?.timeToEmpty ?? 0)
    readonly property bool low: root.pct < 0.2 && !root.charging

    function duration(secs: real): string {
        if (secs <= 0)
            return "";
        const h = Math.floor(secs / 3600);
        const m = Math.round((secs % 3600) / 60);
        return h > 0 ? Tr.tr("%1 h %2 min").arg(h).arg(m) : Tr.tr("%1 min").arg(m);
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.medium

        // Desktop: the graphics card's power draw
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !root.laptop
            spacing: Tokens.spacing.medium

            StyledText {
                text: `${Math.round(Gpu.power ?? 0)} W`
                color: Colours.palette.m3onSurface
                font: Tokens.font.headline.builders.medium.weight(Font.DemiBold).build()
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: Tr.tr("Graphics card")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.medium
                }

                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: Gpu.name || Tr.tr("No GPU detected")
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                }
            }
        }

        // Laptop: charge and state
        RowLayout {
            Layout.fillWidth: true
            visible: root.laptop
            spacing: Tokens.spacing.medium

            StyledText {
                text: `${Math.round(root.pct * 100)}%`
                color: root.low ? Colours.palette.m3error : Colours.palette.m3onSurface
                font: Tokens.font.headline.builders.medium.weight(Font.DemiBold).build()
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.extraSmall

                StyledText {
                    text: root.full ? Tr.tr("Fully charged") : root.charging ? Tr.tr("Charging") : Tr.tr("On battery")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.medium
                }

                StyledRect {
                    Layout.fillWidth: true
                    implicitHeight: 8
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3surfaceContainerHighest

                    StyledRect {
                        width: parent.width * Math.max(0, Math.min(1, root.pct))
                        height: parent.height
                        radius: Tokens.rounding.full
                        color: root.low ? Colours.palette.m3error : root.charging ? Colours.palette.m3tertiary : Colours.palette.m3primary

                        Behavior on width {
                            Anim {}
                        }
                    }
                }
            }
        }

        // Rate and time to empty/full. The row keeps its height and fades its
        // contents instead of collapsing, so a full battery does not shrink the
        // card out from under the widgets below it.
        RowLayout {
            Layout.fillWidth: true
            visible: root.laptop
            spacing: Tokens.spacing.small

            MaterialIcon {
                opacity: root.rate > 0 && !root.full ? 1 : 0
                text: root.charging ? "bolt" : "trending_down"
                color: root.charging ? Colours.palette.m3tertiary : Colours.palette.m3primary
                fontStyle: Tokens.font.icon.small
            }

            StyledText {
                opacity: root.rate > 0 && !root.full ? 1 : 0
                text: `${root.charging ? "+" : "−"}${root.rate.toFixed(1)} W`
                color: Colours.palette.m3onSurface
                font: Tokens.font.label.medium
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                opacity: root.seconds >= 60 && !root.full ? 1 : 0
                text: root.charging ? Tr.tr("Full in %1").arg(root.duration(root.seconds)) : Tr.tr("%1 left").arg(root.duration(root.seconds))
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.medium
            }
        }
    }
}