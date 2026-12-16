import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.images
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    property bool testing: false
    property bool testOk: false
    property string testMessage: ""
    readonly property bool showProfile: Scrobbler.activeProviderKey === "listenbrainz" && Scrobbler.profile !== null

    readonly property list<MenuItem> sourceItems: [
        MenuItem {
            text: "Last.fm"
        },
        MenuItem {
            text: "ListenBrainz"
        }
    ]
    readonly property int sourceIndex: (GlobalConfig.services.activeScrobbler ?? "lastfm") === "listenbrainz" ? 1 : 0

    function runTest(): void {
        testing = true;
        testMessage = "";
        Scrobbler.testProvider("listenbrainz", (ok, message) => {
            testing = false;
            testOk = ok;
            testMessage = message;
        });
    }

    title: Tr.tr("ListenBrainz")
    isSubPage: true

    Component.onCompleted: {
        if (Scrobbler.activeProviderKey === "listenbrainz" && (GlobalConfig.services.listenbrainzUsername ?? "") !== "" && (GlobalConfig.services.listenbrainzToken ?? "") !== "")
            Scrobbler.refreshProfile(false);
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.medium

        SectionHeader {
            first: true
            text: Tr.tr("Source")
        }

        SelectRow {
            Layout.fillWidth: true
            label: Tr.tr("Active provider")
            subtext: Tr.tr("Which service the dashboard tab and desktop widgets show")
            menuOnTop: true
            menuItems: root.sourceItems
            active: root.sourceItems[root.sourceIndex]
            onSelected: item => {
                GlobalConfig.services.activeScrobbler = root.sourceItems.indexOf(item) === 1 ? "listenbrainz" : "lastfm";
                GlobalConfig.save();
            }
        }

        SectionHeader {
            text: Tr.tr("Account")
        }

        ToggleRow {
            Layout.fillWidth: true
            first: true
            text: Tr.tr("Enable ListenBrainz")
            subtext: Tr.tr("Show your profile, recent listens, artist and album info")
            checked: GlobalConfig.services.listenbrainzEnabled
            onToggled: {
                GlobalConfig.services.listenbrainzEnabled = checked;
                GlobalConfig.save();
            }
        }

        TextFieldRow {
            label: Tr.tr("Username")
            subtext: Tr.tr("Your ListenBrainz username")
            value: GlobalConfig.services.listenbrainzUsername
            placeholderText: "listenbrainz-user"
            onEditingFinished: value => {
                GlobalConfig.services.listenbrainzUsername = value.trim();
                GlobalConfig.save();
            }
        }

        TextFieldRow {
            label: Tr.tr("User token")
            subtext: Tr.tr("From your ListenBrainz settings; required for private profiles")
            value: GlobalConfig.services.listenbrainzToken
            placeholderText: Tr.tr("User token")
            field.echoMode: TextInput.Password
            onEditingFinished: value => {
                GlobalConfig.services.listenbrainzToken = value.trim();
                GlobalConfig.save();
            }
        }

        TextFieldRow {
            last: true
            label: Tr.tr("API base")
            subtext: Tr.tr("Leave empty for listenbrainz.org, or point at a compatible server")
            value: GlobalConfig.services.listenbrainzApiBase
            placeholderText: "https://api.listenbrainz.org"
            onEditingFinished: value => {
                GlobalConfig.services.listenbrainzApiBase = value.trim();
                GlobalConfig.save();
            }
        }

        SectionHeader {
            text: Tr.tr("Connection")
        }

        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: !root.showProfile
            implicitHeight: connectionRow.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: connectionRow

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                TextButton {
                    type: TextButton.Tonal
                    text: root.testing ? Tr.tr("Testing…") : Tr.tr("Test connection")
                    disabled: root.testing
                    onClicked: root.runTest()
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.testMessage !== ""
                    text: root.testMessage
                    color: root.testOk ? Colours.palette.m3primary : Colours.palette.m3error
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }

                TextButton {
                    text: Tr.tr("Get token")
                    onClicked: Qt.openUrlExternally("https://listenbrainz.org/settings/")
                }
            }
        }

        ConnectedRect {
            Layout.fillWidth: true
            visible: root.showProfile
            last: true
            implicitHeight: profileRow.implicitHeight + Tokens.padding.medium * 2

            RowLayout {
                id: profileRow

                anchors.fill: parent
                anchors.margins: Tokens.padding.medium
                anchors.leftMargin: Tokens.padding.largeIncreased
                anchors.rightMargin: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                StyledClippingRect {
                    implicitWidth: 44
                    implicitHeight: 44
                    radius: width / 2
                    color: Colours.palette.m3surfaceContainerHigh

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "person"
                        color: Colours.palette.m3outline
                        fontStyle: Tokens.font.icon.medium
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        text: Scrobbler.profile?.name ?? ""
                        font: Tokens.font.title.small
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: Scrobbler.profile ? Tr.tr("%1 listens").arg(Scrobbler.formatCount(Scrobbler.profile.playcount)) : ""
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                        elide: Text.ElideRight
                    }
                }

                TextButton {
                    text: Tr.tr("Open profile")
                    onClicked: Qt.openUrlExternally(Scrobbler.profile?.url ?? "")
                }
            }
        }

        SectionHeader {
            text: Tr.tr("Display")
        }

        StepperRow {
            first: true
            label: Tr.tr("Refresh interval")
            subtext: Tr.tr("How often the dashboard and feed data are checked (seconds). Desktop widgets have their own interval.")
            value: Math.round((GlobalConfig.services.listenbrainzRefreshInterval ?? 30000) / 1000)
            from: 10
            to: 300
            stepSize: 5
            onMoved: value => {
                GlobalConfig.services.listenbrainzRefreshInterval = Math.round(value) * 1000;
                GlobalConfig.save();
            }
        }

        StepperRow {
            last: true
            label: Tr.tr("Recent listens")
            subtext: Tr.tr("How many listens to show")
            value: GlobalConfig.services.listenbrainzRecentLimit ?? 10
            from: 1
            to: 50
            stepSize: 1
            onMoved: value => {
                GlobalConfig.services.listenbrainzRecentLimit = Math.round(value);
                GlobalConfig.save();
            }
        }

        SectionHeader {
            text: Tr.tr("About")
        }

        RowButton {
            first: true
            last: true
            icon: "open_in_new"
            text: Tr.tr("ListenBrainz API")
            subtext: Tr.tr("Profile, listens, artist and album data provided by ListenBrainz")
            onClicked: Qt.openUrlExternally("https://listenbrainz.readthedocs.io/en/latest/users/api/index.html")
        }
    }
}