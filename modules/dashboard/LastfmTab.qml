pragma ComponentBehavior: Bound

import "lastfm"
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    required property ScreenState screenState

    // Set by Content.qml when this pane is loaded. The pane can stay alive on
    // other dashboard tabs (keepAlive), but it must not keep polling there.
    property int tabIndex: -1

    readonly property bool tabActive: root.tabIndex >= 0 && root.screenState.dashboardTab === root.tabIndex
    readonly property bool surfaceActive: root.screenState.dashboard && root.tabActive

    readonly property string emptyState: {
        if (!Scrobbler.hasCredentials)
            return "setup";
        if (!Scrobbler.enabled)
            return "disabled";
        if (Scrobbler.recentTracks.length > 0)
            return "";
        if (Scrobbler.error !== "")
            return "error";
        if (Scrobbler.loadingRecent || Scrobbler.loadingProfile)
            return "loading";
        return "empty";
    }

    property bool acquired: false

    function syncActive(): void {
        if (root.surfaceActive && !acquired) {
            acquired = true;
            Scrobbler.acquire();
        } else if (!root.surfaceActive && acquired) {
            acquired = false;
            Scrobbler.release();
        }
    }

    onTabIndexChanged: root.syncActive()

    implicitWidth: Tokens.sizes.dashboard.mediaTabWidth
    implicitHeight: 380

    Component.onCompleted: syncActive()
    Component.onDestruction: {
        if (acquired)
            Scrobbler.release();
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.extraLarge
        visible: root.emptyState === ""

        ProfileCard {
            Layout.preferredWidth: 250
            Layout.fillHeight: true
        }

        ColumnLayout {
            Layout.preferredWidth: 350
            Layout.fillHeight: true
            spacing: Tokens.spacing.medium

            HeroCard {
                Layout.fillWidth: true
            }

            RecentList {
                Layout.fillWidth: true
                Layout.fillHeight: true
            }
        }

        Flickable {
            id: detailsFlick

            Layout.fillWidth: true
            Layout.fillHeight: true

            clip: true
            contentWidth: width
            contentHeight: details.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            ScrollBar.vertical: StyledScrollBar {
                flickable: detailsFlick
            }

            ColumnLayout {
                id: details

                width: detailsFlick.width
                spacing: Tokens.spacing.medium

                ArtistCard {
                    Layout.fillWidth: true
                    active: root.surfaceActive
                }

                AlbumCard {
                    Layout.fillWidth: true
                    active: root.surfaceActive
                    visible: Scrobbler.selectedTrack !== null && Scrobbler.selectedTrack.album !== ""
                }
            }
        }
    }

    EmptyState {
        anchors.centerIn: parent
        width: Math.max(220, Math.min(parent.width - Tokens.padding.extraLarge * 2, 440))
        visible: root.emptyState !== ""
        loading: root.emptyState === "loading"
        active: root.surfaceActive
        icon: {
            switch (root.emptyState) {
            case "setup":
                return "settings";
            case "disabled":
                return "music_off";
            case "error":
                return "cloud_off";
            default:
                return "music_off";
            }
        }
        title: {
            switch (root.emptyState) {
            case "setup":
                return Tr.tr("Set up %1").arg(Scrobbler.providerName);
            case "disabled":
                return Tr.tr("%1 is off").arg(Scrobbler.providerName);
            case "error":
                return Tr.tr("Could not reach %1").arg(Scrobbler.providerName);
            case "loading":
                return Tr.tr("Loading your listens…");
            default:
                return Tr.tr("No listens yet");
            }
        }
        subtitle: {
            switch (root.emptyState) {
            case "setup":
                return Tr.tr("Add your username and token in Settings → Services → %1.").arg(Scrobbler.providerName);
            case "disabled":
                return Tr.tr("Enable it in Settings → Services → %1.").arg(Scrobbler.providerName);
            case "error":
                return Scrobbler.error;
            case "loading":
                return "";
            default:
                return Tr.tr("Listens will show up here once you listen to something.");
            }
        }
        actionText: root.emptyState === "error" ? Tr.tr("Retry") : ""
        onAction: Scrobbler.reload(true)
    }

    Connections {
        function onDashboardChanged(): void {
            root.syncActive();
        }

        function onDashboardTabChanged(): void {
            root.syncActive();
        }

        target: root.screenState
    }
}
