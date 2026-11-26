pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia
import Caelestia.Components
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Profile")

    readonly property string facePath: `${Paths.home}/.face`
    // The uncropped picture, kept so the crop can be changed again. Written on
    // the first apply, then the dashboard's picker keeps it in step.
    readonly property string sourcePath: `${Paths.home}/.face.src`
    // saveItem() writes through QImage::save(), which picks a format from the
    // file extension; "~/.face" has none, so grab to a PNG and copy it over.
    readonly property string cropTempPath: `${Paths.home}/.face.crop.png`

    property string editorSource: ""
    property bool facePresent: false
    property real previewH: 0
    property real previewV: 0
    property int revision: 0

    readonly property bool cropReady: root.editorSource !== "" && crop.status === Image.Ready

    function reload(): void {
        root.editorSource = CUtils.fileExists(root.sourcePath) ? root.sourcePath : (CUtils.fileExists(root.facePath) ? root.facePath : "");
        root.previewH = 0;
        root.previewV = 0;
        root.facePresent = CUtils.fileExists(root.facePath);
        root.revision++;
    }

    function choose(path: string): void {
        const srcUrl = Qt.resolvedUrl(root.sourcePath);
        const faceUrl = Qt.resolvedUrl(root.facePath);
        if (!CUtils.copyFile(Qt.resolvedUrl(path), srcUrl) || !CUtils.copyFile(srcUrl, faceUrl)) {
            Toaster.toast(Tr.tr("Unable to set profile picture"), Paths.shortenHome(path), "error");
            return;
        }
        root.facePresent = true;
        root.reload();
        Toaster.toast(Tr.tr("Profile picture changed"), Paths.shortenHome(path), "image");
    }

    function applyCrop(): void {
        if (!root.cropReady)
            return;
        if (!CUtils.fileExists(root.sourcePath) && !CUtils.copyFile(Qt.resolvedUrl(root.facePath), Qt.resolvedUrl(root.sourcePath))) {
            Toaster.toast(Tr.tr("Unable to save crop"), Paths.shortenHome(root.facePath), "error");
            return;
        }
        CUtils.saveItem(crop.grabItem, Qt.resolvedUrl(root.cropTempPath), () => {
            const ok = CUtils.copyFile(Qt.resolvedUrl(root.cropTempPath), Qt.resolvedUrl(root.facePath));
            CUtils.deleteFile(Qt.resolvedUrl(root.cropTempPath));
            if (!ok) {
                Toaster.toast(Tr.tr("Unable to save crop"), Paths.shortenHome(root.facePath), "error");
                return;
            }
            root.facePresent = true;
            root.revision++;
            Toaster.toast(Tr.tr("Profile picture updated"), Paths.shortenHome(root.facePath), "image");
        }, () => {
            Toaster.toast(Tr.tr("Unable to save crop"), Paths.shortenHome(root.facePath), "error");
        });
    }

    function resetCrop(): void {
        root.previewH = 0;
        root.previewV = 0;
    }

    Component.onCompleted: root.reload()

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SectionHeader {
            first: true
            text: Tr.tr("Profile picture")
        }

        StyledText {
            Layout.fillWidth: true
            text: Tr.tr("Shown on the dashboard and the lock screen. Drag the picture to pick the part that stays visible.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        StyledClippingRect {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: Math.min(root.cappedWidth * 0.6, 360)
            Layout.preferredHeight: Layout.preferredWidth
            color: Colours.tPalette.m3surfaceContainer
            radius: Tokens.rounding.large

            CropViewport {
                id: crop

                anchors.fill: parent
                visible: root.editorSource !== ""
                source: root.editorSource !== "" ? `file://${root.editorSource}?v=${root.revision}` : ""
                hOffset: root.previewH
                vOffset: root.previewV
                onPanRequested: (h, v) => {
                    root.previewH = h;
                    root.previewV = v;
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                visible: !crop.visible
                spacing: Tokens.spacing.extraSmall

                MaterialIcon {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.facePresent ? "person" : "person_add"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.extraLarge
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: Tr.tr("No profile picture")
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.large
                }
            }
        }

        ButtonRow {
            Layout.alignment: Qt.AlignHCenter
            spacing: Tokens.spacing.small

            IconTextButton {
                icon: "image"
                text: Tr.tr("Choose image")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                onClicked: picker.open()

                FileDialog {
                    id: picker

                    title: Tr.tr("Select a profile picture")
                    filterLabel: Tr.tr("Image files")
                    filters: Images.validImageExtensions
                    onAccepted: path => root.choose(path)
                }
            }

            IconTextButton {
                icon: "check"
                text: Tr.tr("Apply")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Filled
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                disabled: !root.cropReady
                onClicked: root.applyCrop()
            }

            IconTextButton {
                icon: "restart_alt"
                text: Tr.tr("Reset")
                font: Tokens.font.body.large
                isRound: true
                shapeMorph: true
                type: IconTextButton.Tonal
                horizontalPadding: Tokens.padding.extraLarge
                verticalPadding: Tokens.padding.medium
                disabled: !root.cropReady
                onClicked: root.resetCrop()
            }
        }
    }
}
