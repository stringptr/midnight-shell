pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import qs.modules.background.desktopicons

// "Add Widget" panel: pick a widget and it lands where the menu was opened.
// Each card draws the widget live at its default size, so the look is visible
// before it is placed. The grid scrolls once there are more widgets than fit.
Item {
    id: root

    property var controller: null
    property bool open: false
    property point at
    property var cell: null

    readonly property real panelMaxHeight: Math.max(240, root.height - Tokens.padding.large * 2)
    // Fixed chrome: title, hint, the spacing between them and the panel's own
    // margins. What is left is the most the scrolling grid may take.
    readonly property real chromeHeight: title.implicitHeight + hint.implicitHeight + content.spacing * 2 + Tokens.padding.large * 2

    function openAt(x: real, y: real, target: var): void {
        at = Qt.point(x, y);
        cell = target;
        open = true;
    }

    function add(type: string, variant: string): void {
        open = false;
        root.controller.addWidget(type, cell, variant ?? "");
    }

    anchors.fill: parent
    visible: panel.opacity > 0

    MouseArea {
        anchors.fill: parent
        enabled: root.open
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: root.open = false
    }

    Elevation {
        id: panel

        x: Math.max(Tokens.padding.large, Math.min(root.width - width - Tokens.padding.large, root.at.x))
        y: Math.max(Tokens.padding.large, Math.min(root.height - height - Tokens.padding.large, root.at.y))
        width: Math.min(root.width - Tokens.padding.large * 2, grid.implicitWidth + Tokens.padding.large * 2)
        height: Math.min(root.panelMaxHeight, content.implicitHeight + Tokens.padding.large * 2)
        radius: Tokens.rounding.large
        level: 2
        opacity: root.open ? 1 : 0
        scale: root.open ? 1 : 0.9
        transformOrigin: Item.TopLeft

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }

        Behavior on scale {
            Anim {
                type: Anim.FastSpatial
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
        }

        StyledRect {
            anchors.fill: parent
            radius: parent.radius
            color: GlobalConfig.appearance.pitchBlack ? "#000000" : Colours.palette.m3surfaceContainerLow

            ColumnLayout {
                id: content

                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                StyledText {
                    id: title

                    text: qsTr("Add Widget")
                    font: Tokens.font.title.medium
                }

                Flickable {
                    id: scroller

                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(120, Math.min(grid.implicitHeight, root.panelMaxHeight - root.chromeHeight))
                    clip: true
                    contentWidth: width
                    contentHeight: grid.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds

                    ScrollBar.vertical: StyledScrollBar {
                        flickable: scroller
                    }

                    GridLayout {
                        id: grid

                        width: scroller.width
                        columns: 2
                        rowSpacing: Tokens.spacing.small
                        columnSpacing: Tokens.spacing.small

                        Repeater {
                            model: root.controller?.widgetCatalog?.types ?? []

                            StyledRect {
                                id: card

                                required property var modelData

                                property string chosen: ""

                                implicitWidth: 200
                                implicitHeight: cardColumn.implicitHeight + Tokens.padding.large * 2
                                radius: Tokens.rounding.medium
                                color: Colours.palette.m3surfaceContainer

                                ColumnLayout {
                                    id: cardColumn

                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: Tokens.padding.large
                                    spacing: Tokens.spacing.small

                                    WidgetPreview {
                                        Layout.alignment: Qt.AlignHCenter
                                        type: card.modelData.type
                                        variant: card.chosen
                                        controller: root.controller
                                        active: root.open || panel.opacity > 0
                                        maxWidth: card.implicitWidth - Tokens.padding.large * 2
                                        maxHeight: 84
                                    }

                                    StyledText {
                                        Layout.alignment: Qt.AlignHCenter
                                        Layout.fillWidth: true
                                        horizontalAlignment: Text.AlignHCenter
                                        text: card.modelData.name
                                        elide: Text.ElideRight
                                    }

                                    Item {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: chips.implicitHeight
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
                                        Layout.alignment: Qt.AlignHCenter
                                        icon: "add"
                                        text: qsTr("Add")
                                        type: IconTextButton.Filled
                                        onClicked: root.add(card.modelData.type, card.chosen)
                                    }
                                }
                            }
                        }
                    }
                }

                StyledText {
                    id: hint

                    text: qsTr("Drag a widget's corner to resize it; right-click for more")
                    color: Colours.palette.m3outline
                }
            }
        }
    }
}