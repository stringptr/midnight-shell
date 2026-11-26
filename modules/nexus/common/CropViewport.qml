pragma ComponentBehavior: Bound

import QtQuick

// Pan-only crop viewport. The picture is drawn covering this box and the user
// drags it inside the room its aspect ratio leaves. hOffset/vOffset are -1..1
// per axis (-1 shows the left/top edge, 1 the right/bottom edge), the same
// values the image cache provider applies to the real wallpaper, so what shows
// here matches what a wallpaper crops to.
Item {
    id: root

    property url source
    property real hOffset: 0
    property real vOffset: 0

    // The image-only item that "apply" grabs, so the guides below never bake
    // into a saved crop.
    readonly property alias grabItem: clipper
    readonly property int status: img.status
    readonly property bool panEnabled: rangeX > 0 || rangeY > 0

    signal panRequested(real h, real v)
    signal panFinished(real h, real v)

    readonly property real sourceAspect: (img.implicitWidth > 0 && img.implicitHeight > 0) ? img.implicitWidth / img.implicitHeight : (height > 0 ? width / height : 1)
    readonly property real containerAspect: height > 0 ? width / height : 1
    readonly property real drawnWidth: sourceAspect > containerAspect ? height * sourceAspect : width
    readonly property real drawnHeight: sourceAspect > containerAspect ? height : width / sourceAspect
    readonly property real rangeX: Math.max(0, (drawnWidth - width) / 2)
    readonly property real rangeY: Math.max(0, (drawnHeight - height) / 2)

    function clamp(value: real, lo: real, hi: real): real {
        return Math.max(lo, Math.min(hi, value));
    }

    Item {
        id: clipper

        anchors.fill: parent
        clip: true

        Image {
            id: img

            asynchronous: true
            source: root.source
            fillMode: Image.PreserveAspectCrop
            // No sourceSize: implicitWidth/Height have to stay the file's real
            // size for the cover fit above.
            width: root.drawnWidth
            height: root.drawnHeight
            x: -root.rangeX * (1 + root.hOffset)
            y: -root.rangeY * (1 + root.vOffset)
        }
    }

    // Guides only. Outside the grab target on purpose.
    Item {
        anchors.fill: parent
        opacity: 0.35

        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.width: 1
            border.color: "white"
        }

        Rectangle {
            x: parent.width / 3
            width: 1
            height: parent.height
            color: "white"
        }

        Rectangle {
            x: parent.width * 2 / 3
            width: 1
            height: parent.height
            color: "white"
        }

        Rectangle {
            y: parent.height / 3
            width: parent.width
            height: 1
            color: "white"
        }

        Rectangle {
            y: parent.height * 2 / 3
            width: parent.width
            height: 1
            color: "white"
        }
    }

    MouseArea {
        id: drag

        anchors.fill: parent
        preventStealing: true
        cursorShape: root.panEnabled ? Qt.ClosedHandCursor : Qt.ArrowCursor

        property real startH: 0
        property real startV: 0
        property real lastH: 0
        property real lastV: 0
        property real pressX: 0
        property real pressY: 0

        onPressed: event => {
            drag.startH = root.hOffset;
            drag.startV = root.vOffset;
            drag.lastH = root.hOffset;
            drag.lastV = root.vOffset;
            drag.pressX = event.x;
            drag.pressY = event.y;
        }

        onPositionChanged: event => {
            if (!drag.pressed)
                return;
            drag.lastH = root.rangeX > 0 ? root.clamp(drag.startH - (event.x - drag.pressX) / root.rangeX, -1, 1) : drag.startH;
            drag.lastV = root.rangeY > 0 ? root.clamp(drag.startV - (event.y - drag.pressY) / root.rangeY, -1, 1) : drag.startV;
            root.panRequested(drag.lastH, drag.lastV);
        }

        onReleased: root.panFinished(drag.lastH, drag.lastV)
    }
}
