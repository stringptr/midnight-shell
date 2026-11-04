pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// A sticky note typed straight on the desktop. The text is kept in the
// widget's config, saved shortly after typing stops. Notes taller than the card
// scroll inside it, with the ends fading out as a hint that there is more.
Item {
    id: root

    property var frame
    property var controller

    readonly property string savedText: frame?.config.text ?? ""
    // Previews (the Add-widget picker and the config page) look the same but
    // must not take focus or write back to a placed widget.
    readonly property bool isPreview: frame?.isPreview === true

    onSavedTextChanged: {
        if (!area.activeFocus && area.text !== savedText)
            area.text = savedText;
    }

    function save(): void {
        if (root.isPreview)
            return;
        root.frame.setConfig({ text: area.text });
    }

    // Keep the caret in view as text is typed, so a note that grows past the
    // card follows along instead of hiding the line being written.
    function ensureCursorVisible(): void {
        const rect = area.cursorRectangle;
        if (rect.height <= 0)
            return;
        const margin = Math.max(8, area.font.pixelSize);
        const top = rect.y;
        const bottom = rect.y + rect.height;
        if (top < flick.contentY + margin)
            flick.contentY = Math.max(0, top - margin);
        else if (bottom > flick.contentY + flick.height - margin)
            flick.contentY = Math.min(Math.max(0, flick.contentHeight - flick.height), bottom - flick.height + margin);
    }

    Timer {
        id: saveTimer

        interval: 600
        onTriggered: root.save()
    }

    VerticalFadeFlickable {
        id: flick

        anchors.fill: parent
        contentWidth: width
        contentHeight: area.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        fadeAmount: 0.16

        TextArea.flickable: TextArea {
            id: area

            text: root.savedText
            readOnly: root.isPreview
            placeholderText: qsTr("Write something...")
            placeholderTextColor: Colours.palette.m3outline
            color: Colours.palette.m3onSurface
            selectionColor: Qt.alpha(Colours.palette.m3primary, 0.35)
            selectedTextColor: Colours.palette.m3onSurface
            font: Tokens.font.body.medium
            wrapMode: TextEdit.Wrap
            padding: 0
            background: null
            onTextChanged: {
                if (!root.isPreview && text !== root.savedText)
                    saveTimer.restart();
            }
            onActiveFocusChanged: {
                if (!activeFocus && !root.isPreview && text !== root.savedText) {
                    saveTimer.stop();
                    root.save();
                }
            }
            onCursorRectangleChanged: root.ensureCursorVisible()
            Keys.onEscapePressed: root.controller?.grabKeyboard()
        }
    }
}
