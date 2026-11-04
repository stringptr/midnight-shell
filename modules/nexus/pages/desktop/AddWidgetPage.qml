pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common
import qs.modules.background.desktopicons

// The Add-widget gallery: every type the catalog offers, each drawn live at its
// default size so the look is visible before it lands. Styles can be picked
// here too; the widget is placed in the first free spot on the target screen.
PageBase {
    id: root

    readonly property string screenName: root.nState.targetScreen || root.nState.screen?.name || ""
    readonly property var controller: DesktopLayout.controllerFor(root.screenName)
    readonly property WidgetCatalog catalog: WidgetCatalog {}

    function add(type: string, variant: string): void {
        root.controller?.addWidget(type, null, variant ?? "");
        root.nState.closeSubPage();
    }

    title: Tr.tr("Add widget")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.small

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.rightMargin: Tokens.padding.small
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("Widgets land in the first free spot on the desktop; drag them there to move and resize.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        Repeater {
            model: root.catalog.types

            StyledRect {
                id: card

                required property var modelData

                property string chosen: ""

                Layout.fillWidth: true
                implicitHeight: cardRow.implicitHeight + Tokens.padding.large * 2
                radius: Tokens.rounding.large
                color: Colours.palette.m3surfaceContainerHigh
                border.width: 1
                border.color: Qt.alpha(Colours.palette.m3onSurface, 0.1)

                RowLayout {
                    id: cardRow

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.large
                    spacing: Tokens.spacing.large

                    WidgetPreview {
                        Layout.alignment: Qt.AlignVCenter
                        type: card.modelData.type
                        variant: card.chosen
                        controller: root.controller
                        maxWidth: 170
                        maxHeight: 130
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: Tokens.spacing.small

                        StyledText {
                            Layout.fillWidth: true
                            text: card.modelData.name
                            color: Colours.palette.m3onSurface
                            font: Tokens.font.title.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: {
                                const info = root.catalog.variantInfo(card.modelData.type, card.chosen);
                                return Tr.tr("Default size %1 × %2").arg(info.size.w).arg(info.size.h);
                            }
                            color: Colours.palette.m3outline
                            font: Tokens.font.label.small
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: chips.implicitHeight
                            Layout.topMargin: Tokens.spacing.extraSmall
                            visible: chips.visible

                            VariantChips {
                                id: chips

                                width: parent.width
                                type: card.modelData.type
                                value: card.chosen
                                onChosen: variantId => card.chosen = variantId
                            }
                        }

                        IconTextButton {
                            Layout.topMargin: Tokens.spacing.extraSmall
                            icon: "add"
                            text: Tr.tr("Add")
                            type: IconTextButton.Filled
                            onClicked: root.add(card.modelData.type, card.chosen)
                        }
                    }
                }
            }
        }
    }
}
