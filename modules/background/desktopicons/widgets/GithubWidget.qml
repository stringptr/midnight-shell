pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services

// GitHub contributions as squares or a line graph, over the last week or
// month. The calendar comes from a public mirror that needs no token; the name
// is set once under Desktop.
Item {
    id: root

    property var frame
    property var controller

    readonly property real gap: 6

    readonly property string user: (GlobalConfig.background.desktopWidgets?.githubUser ?? "").trim()
    readonly property bool userValid: /^[A-Za-z0-9-]+$/.test(root.user)

    readonly property string variant: root.frame?.variant || "week"
    readonly property bool monthView: root.variant.startsWith("month")
    readonly property bool lineView: root.variant.endsWith("line")

    // The last 30 days, oldest first, so today is the last square
    property var days: []
    property int total: 0
    property int hovered: -1
    property string error

    readonly property var shown: root.monthView ? root.days : root.days.slice(-7)

    readonly property string message: {
        if (root.user === "")
            return Tr.tr("Set a GitHub name under Desktop");
        if (!root.userValid)
            return Tr.tr("That is not a valid GitHub name");
        if (root.days.length > 0)
            return "";
        return root.error !== "" ? root.error : Tr.tr("Loading...");
    }

    readonly property var hoveredDay: {
        const day = root.hovered >= 0 && root.hovered < root.shown.length ? root.shown[root.hovered] : null;
        if (!day)
            return null;
        return {
            date: Qt.formatDate(new Date(`${day.date}T00:00:00`), "d MMM"),
            count: day.count
        };
    }

    readonly property int peak: root.shown.reduce((n, d) => Math.max(n, d.count), 0)

    function levelColour(level: int): color {
        if (level <= 0)
            return Qt.alpha(Colours.palette.m3outlineVariant, 0.35);
        return Qt.alpha(Colours.palette.m3primary, 0.3 + 0.175 * Math.min(4, level));
    }

    function monthDates(): var {
        const now = new Date();
        return Array.from({
            length: 30
        }, (_, i) => {
            const day = new Date(now.getFullYear(), now.getMonth(), now.getDate() - (29 - i));
            const month = String(day.getMonth() + 1).padStart(2, "0");
            const date = String(day.getDate()).padStart(2, "0");
            return `${day.getFullYear()}-${month}-${date}`;
        });
    }

    function reload(): void {
        root.days = [];
        root.total = 0;
        root.hovered = -1;
        root.error = "";
        if (!root.userValid)
            return;
        fetch.running = false;
        fetch.running = true;
    }

    function parse(json: string): void {
        let data;
        try {
            data = JSON.parse(json);
        } catch (e) {
            root.error = Tr.tr("Could not read the contributions data");
            console.warn(lc, `Contributions: unreadable response: ${e}`);
            return;
        }

        const list = Array.isArray(data?.contributions) ? data.contributions : [];
        if (list.length === 0) {
            root.error = Tr.tr("No contributions came back for this name");
            return;
        }

        const byDate = {};
        for (const day of list)
            byDate[day.date] = day;

        root.days = root.monthDates().map(date => ({
                    date: date,
                    count: byDate[date]?.count ?? 0,
                    level: byDate[date]?.level ?? 0
                }));
        root.total = root.days.slice(-(root.monthView ? 30 : 7)).reduce((sum, day) => sum + day.count, 0);
        root.error = "";
    }

    Component.onCompleted: root.reload()
    onUserChanged: root.reload()

    LoggingCategory {
        id: lc

        name: "caelestia.qml.modules.background.widgets.github"
        defaultLogLevel: LoggingCategory.Warning
    }

    Process {
        id: fetch

        running: false
        command: ["sh", "-c", `curl -fsSL --max-time 20 "https://github-contributions-api.jogruber.de/v4/${root.user}?y=last"`]

        stderr: StdioCollector {
            onStreamFinished: {
                const complaint = text.trim();
                if (complaint !== "" && root.days.length === 0)
                    root.error = complaint;
            }
        }

        stdout: StdioCollector {
            onStreamFinished: root.parse(text)
        }
    }

    Timer {
        interval: 1800000
        repeat: true
        running: true
        onTriggered: root.reload()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.small

        StyledText {
            Layout.fillWidth: true
            visible: root.message !== ""
            wrapMode: Text.Wrap
            text: root.message
            color: root.error !== "" ? Colours.palette.m3error : Colours.palette.m3outline
            font: Tokens.font.label.medium
        }

        // Week: seven squares sharing the width
        Item {
            id: weekRow

            readonly property real cell: Math.max(2, (width - 6 * root.gap) / 7)

            Layout.fillWidth: true
            implicitHeight: cell
            visible: root.days.length > 0 && !root.monthView && !root.lineView

            Row {
                spacing: root.gap

                Repeater {
                    model: root.shown

                    StyledRect {
                        required property var modelData
                        required property int index

                        border.width: root.hovered === index ? 1 : 0
                        border.color: Colours.palette.m3primary
                        width: weekRow.cell
                        height: weekRow.cell
                        radius: Math.min(Tokens.rounding.medium, weekRow.cell / 3)
                        color: root.levelColour(modelData.level)

                        HoverHandler {
                            onHoveredChanged: {
                                if (hovered)
                                    root.hovered = index;
                                else if (root.hovered === index)
                                    root.hovered = -1;
                            }
                        }
                    }
                }
            }
        }

        // Month: thirty squares, ten to a row
        Item {
            id: monthGridItem

            readonly property real cell: Math.max(2, (width - 9 * root.gap) / 10)

            Layout.fillWidth: true
            implicitHeight: monthGrid.height
            visible: root.days.length > 0 && root.monthView && !root.lineView

            Grid {
                id: monthGrid

                columns: 10
                spacing: root.gap

                Repeater {
                    model: root.shown

                    StyledRect {
                        required property var modelData
                        required property int index

                        width: monthGridItem.cell
                        height: monthGridItem.cell
                        border.width: root.hovered === index ? 1 : 0
                        border.color: Colours.palette.m3primary
                        radius: Math.min(Tokens.rounding.medium, 4)
                        color: root.levelColour(modelData.level)

                        HoverHandler {
                            onHoveredChanged: {
                                if (hovered)
                                    root.hovered = index;
                                else if (root.hovered === index)
                                    root.hovered = -1;
                            }
                        }
                    }
                }
            }
        }

        // Line graph: the same days against the busiest one on the card
        Canvas {
            id: ghLine

            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 40
            visible: root.days.length > 0 && root.lineView

            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);
                if (root.shown.length < 2 || root.peak <= 0)
                    return;

                const step = width / (root.shown.length - 1);
                const top = 2;
                const bottom = height - 12;

                ctx.beginPath();
                ctx.lineWidth = 2;
                ctx.lineJoin = "round";
                ctx.lineCap = "round";
                ctx.strokeStyle = Colours.palette.m3primary;
                root.shown.forEach((day, i) => {
                    const x = i * step;
                    const y = bottom - (day.count / root.peak) * (bottom - top);
                    if (i === 0)
                        ctx.moveTo(x, y);
                    else
                        ctx.lineTo(x, y);
                });
                ctx.stroke();

                const last = root.shown[root.shown.length - 1];
                ctx.fillStyle = Colours.palette.m3primary;
                ctx.beginPath();
                ctx.arc(width, bottom - (last.count / root.peak) * (bottom - top), 3, 0, Math.PI * 2);
                ctx.fill();
            }

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: {
                if (visible)
                    requestPaint();
            }

            Connections {
                function onShownChanged(): void {
                    ghLine.requestPaint();
                }
                function onPeakChanged(): void {
                    ghLine.requestPaint();
                }

                target: root
            }
        }

        StyledText {
            readonly property int total: root.shown.reduce((sum, day) => sum + day.count, 0)

            Layout.fillWidth: true
            visible: root.days.length > 0
            horizontalAlignment: Text.AlignRight
            text: root.hoveredDay ? root.hoveredDay.date + " · " + (root.hoveredDay.count === 1 ? Tr.tr("1 commit") : Tr.tr("%1 commits").arg(root.hoveredDay.count)) : root.monthView ? Tr.tr("%1 in 30 days").arg(total) : Tr.tr("%1 this week").arg(total)
            color: root.hoveredDay ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.small
        }
    }
}