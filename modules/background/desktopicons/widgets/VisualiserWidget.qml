pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Components
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.services

// Audio bars as a desktop widget. Reuses the same painted component the
// wallpaper visualiser draws with, so the look matches, but it is scoped to
// this card rather than the whole screen.
Item {
    id: root

    property var frame
    property var controller

    // Keep cava running while this widget is loaded
    ServiceRef {
        service: Audio.cava
    }

    VisualiserBars {
        id: bars

        anchors.fill: parent
        values: Audio.cava.values
        primaryColor: Qt.alpha(Colours.palette.m3primary, 0.7)
        secondaryColor: Qt.alpha(Colours.palette.m3inversePrimary, 0.7)
        rounding: Tokens.rounding.medium
        spacing: Tokens.spacing.extraSmall
        animationDuration: Tokens.anim.durations.expressiveDefaultEffects
    }

    FrameAnimation {
        running: root.visible

        onTriggered: bars.advance(frameTime)
    }
}
