pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.background.desktopicons

// A live, non-interactive render of one widget type and variant, at its default
// cell size, scaled down to fit the space offered. Both the Add-widget pickers
// and the per-widget config page draw through this, so what you see here is the
// same QML the desktop loads.
//
// The widget reads `frame` exactly as it does on the desktop, so the stub
// below mirrors the desktop frame's surface: width, height, x, y, span, variant,
// config, isPreview and setConfig.
Item {
    id: root

    required property string type
    property string variant: ""
    property var controller: null
    property var config: ({})
    // Called with a config patch when a widget in the preview edits itself.
    property var configSetter: null
    // How far the preview may grow before it is scaled down.
    property real maxWidth: 10000
    property real maxHeight: 10000
    property real cell: 56
    property bool showLabel: true
    // Preview widgets can be expensive (timers, network, audio), so callers
    // that keep the preview alive while hidden can switch loading off.
    property bool active: true

    readonly property WidgetCatalog catalog: WidgetCatalog {}
    readonly property var baseInfo: root.catalog.info(root.type)
    readonly property var info: root.catalog.variantInfo(root.type, root.variant)
    readonly property bool framed: root.info.frameless !== true
    readonly property real naturalW: Math.max(1, root.info.size?.w ?? 2) * root.cell
    readonly property real naturalH: Math.max(1, root.info.size?.h ?? 2) * root.cell
    readonly property real fit: Math.max(0.05, Math.min(1, root.maxWidth / root.naturalW, root.maxHeight / root.naturalH))

    implicitWidth: root.naturalW * root.fit
    implicitHeight: root.naturalH * root.fit

    // The desktop frame's surface, stood in for. `viewport` is the natural-size
    // box the widget actually lays out against, before the fit scale.
    QtObject {
        id: frameStub

        readonly property real width: viewport.width
        readonly property real height: viewport.height
        readonly property real x: 0
        readonly property real y: 0
        readonly property var span: ({
                w: root.info.size?.w ?? 2,
                h: root.info.size?.h ?? 2
            })
        readonly property string variant: root.variant
        readonly property var config: root.config
        readonly property bool isPreview: true

        function setConfig(patch: var): void {
            if (root.configSetter)
                root.configSetter(patch);
        }
    }

    Item {
        id: viewport

        width: root.naturalW
        height: root.naturalH
        scale: root.fit
        transformOrigin: Item.TopLeft

        // A mock of the desktop card, so framed widgets read as they will on
        // the wallpaper. Frameless widgets cover the whole preview instead.
        StyledRect {
            id: mockCard

            visible: root.framed
            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.extraLarge / 2
            anchors.rightMargin: Tokens.padding.extraLarge / 2
            anchors.topMargin: Tokens.padding.small
            anchors.bottomMargin: Tokens.padding.extraLargeIncreased
            radius: Tokens.rounding.extraLarge
            color: Qt.alpha(Colours.palette.m3surfaceContainer, 0.4)
            border.width: 1
            border.color: Qt.alpha(Colours.palette.m3onSurface, 0.12)
        }

        Loader {
            id: loader

            readonly property string targetUrl: root.catalog.sourceUrl(root.type, root.variant)

            anchors.fill: root.framed ? mockCard : parent
            anchors.margins: root.framed ? Tokens.padding.large : 0
            asynchronous: true
            active: root.active
            source: root.active ? targetUrl : ""

            onLoaded: {
                if (item) {
                    item.frame = frameStub;
                    item.controller = root.controller;
                }
            }
        }

        // A preview is not a live widget: consume clicks so a control inside it
        // cannot add tasks, type notes or otherwise change real state.
        MouseArea {
            anchors.fill: loader
            enabled: root.active
            acceptedButtons: Qt.AllButtons
        }

        StyledText {
            visible: root.framed && root.showLabel
            anchors.horizontalCenter: mockCard.horizontalCenter
            anchors.top: mockCard.bottom
            anchors.topMargin: Tokens.padding.small
            text: root.info.name
            color: Colours.palette.m3onSurface
            font: Tokens.font.label.small
        }
    }
}
