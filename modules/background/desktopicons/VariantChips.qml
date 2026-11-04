pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.background.desktopicons

// A row of small buttons choosing one of a type's looks, plus its default. A
// type with no variants renders nothing. Flow wraps the chips to the width the
// caller gives it.
Flow {
    id: root

    required property string type
    property string value: ""

    signal chosen(string variantId)

    readonly property WidgetCatalog catalog: WidgetCatalog {}
    readonly property var base: root.catalog.info(root.type)
    readonly property var entries: [{
            id: "",
            name: Tr.tr("Default")
        }].concat(root.base.variants ?? [])

    visible: (root.base.variants?.length ?? 0) > 0
    spacing: Tokens.spacing.extraSmall

    Repeater {
        model: root.entries

        StyledRect {
            id: chip

            required property var modelData

            implicitWidth: chipText.implicitWidth + Tokens.padding.medium * 2
            implicitHeight: chipText.implicitHeight + Tokens.padding.small * 2
            radius: Tokens.rounding.full
            color: root.value === chip.modelData.id ? Colours.palette.m3secondaryContainer : Colours.palette.m3surfaceContainerHigh
            border.width: 1
            border.color: root.value === chip.modelData.id ? "transparent" : Qt.alpha(Colours.palette.m3onSurface, 0.12)

            StyledText {
                id: chipText

                anchors.centerIn: parent
                text: chip.modelData.name
                color: root.value === chip.modelData.id ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                font: Tokens.font.label.small
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: root.chosen(chip.modelData.id)
            }
        }
    }
}
