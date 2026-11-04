pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services

// CPU, GPU, memory and disk use in three shapes. `rings` shows one dial per
// resource, `bars` shows them as vertical bars, `line` plots them over time.
// The `-basic` variants drop the GPU and the temperature/details, for a
// smaller card.
Item {
    id: root

    property var frame
    property var controller

    readonly property string style: (root.frame?.variant || "rings-all").split("-")[0]
    readonly property bool basic: (root.frame?.variant || "").endsWith("basic")
    readonly property bool hasGpu: Gpu.type !== Gpu.None && !isNaN(Gpu.percentage)

    function clamp(value: real): real {
        return isNaN(value) ? 0 : Math.max(0, Math.min(1, value));
    }

    // Rebuilt whenever the services tick. `detail` is the secondary line.
    readonly property var metrics: {
        const list = [{
                key: "cpu",
                label: Tr.tr("CPU"),
                value: root.clamp(Cpu.percentage),
                detail: Cpu.temperature > 0 ? Units.formatSensorTemp(Cpu.temperature) : ""
            }];
        if (!root.basic && root.hasGpu)
            list.push({
                key: "gpu",
                label: Tr.tr("GPU"),
                value: root.clamp(Gpu.percentage),
                detail: Gpu.temperature > 0 ? Units.formatSensorTemp(Gpu.temperature) : (Gpu.power > 0 ? `${Math.round(Gpu.power)} W` : "")
            });
        list.push({
            key: "mem",
            label: Tr.tr("Memory"),
            value: root.clamp(Memory.percentage),
            detail: root.basic ? "" : Units.formatKibUsage(Memory.used, Memory.total)
        });
        list.push({
            key: "disk",
            label: Tr.tr("Disk"),
            value: root.clamp(Storage.percentage),
            detail: ""
        });
        return list;
    }

    // Rolling history for the line variant. Kept as plain arrays per key.
    property var history: ({
            cpu: [],
            gpu: [],
            mem: [],
            disk: []
        })
    readonly property int historyLimit: 30

    function sample(): void {
        const next = Object.assign({}, root.history);
        for (const m of root.metrics) {
            const series = [...(next[m.key] ?? []), m.value];
            while (series.length > root.historyLimit)
                series.shift();
            next[m.key] = series;
        }
        root.history = next;
    }

    Timer {
        interval: 2000
        repeat: true
        running: root.style === "line"
        triggeredOnStart: true
        onTriggered: root.sample()
    }

    // --- Rings -------------------------------------------------------------
    Grid {
        anchors.fill: parent
        visible: root.style === "rings"
        columns: Math.max(1, Math.ceil(Math.sqrt(root.metrics.length)))
        rowSpacing: Tokens.spacing.small
        columnSpacing: Tokens.spacing.small

        readonly property real cell: Math.min((width - (columns - 1) * columnSpacing) / columns, (height - (Math.ceil(root.metrics.length / columns) - 1) * rowSpacing) / Math.ceil(root.metrics.length / columns))

        Repeater {
            model: root.metrics

            ColumnLayout {
                id: ring

                required property var modelData

                width: parent.cell
                height: parent.cell
                spacing: 0

                CircularProgress {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillHeight: true
                    implicitSize: Math.min(ring.width, ring.height - ringLabel.implicitHeight)
                    strokeWidth: 6
                    value: ring.modelData.value
                    fgColour: Colours.palette.m3primary
                    bgColour: Colours.palette.m3surfaceContainerHighest

                    StyledText {
                        anchors.centerIn: parent
                        text: `${Math.round(ring.modelData.value * 100)}%`
                        color: Colours.palette.m3onSurface
                        font: Tokens.font.label.small
                    }
                }

                StyledText {
                    id: ringLabel

                    Layout.alignment: Qt.AlignHCenter
                    text: ring.modelData.label
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }
            }
        }
    }

    // --- Bars --------------------------------------------------------------
    RowLayout {
        anchors.fill: parent
        visible: root.style === "bars"
        spacing: Tokens.spacing.medium

        Repeater {
            model: root.metrics

            ColumnLayout {
                id: bar

                required property var modelData

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                spacing: Tokens.spacing.extraSmall

                StyledRect {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.topMargin: Tokens.spacing.small
                    radius: Tokens.rounding.medium
                    color: Colours.palette.m3surfaceContainerHighest

                    StyledRect {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: parent.height * bar.modelData.value
                        radius: parent.radius
                        color: Colours.palette.m3primary

                        Behavior on height {
                            Anim {}
                        }
                    }
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    text: `${Math.round(bar.modelData.value * 100)}%`
                    color: Colours.palette.m3onSurface
                    font: Tokens.font.label.small
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.maximumWidth: bar.width
                    text: bar.modelData.label
                    elide: Text.ElideRight
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.small
                }
            }
        }
    }

    // --- Line --------------------------------------------------------------
    ColumnLayout {
        anchors.fill: parent
        visible: root.style === "line"
        spacing: Tokens.spacing.extraSmall

        Canvas {
            id: chart

            Layout.fillWidth: true
            Layout.fillHeight: true

            readonly property int count: root.historyLimit

            onPaint: {
                const ctx = getContext("2d");
                ctx.clearRect(0, 0, width, height);

                // Baseline and quarter lines
                ctx.strokeStyle = Qt.alpha(Colours.palette.m3outlineVariant, 0.5);
                ctx.lineWidth = 1;
                for (let i = 0; i <= 4; i++) {
                    const y = (height - 1) * (i / 4);
                    ctx.beginPath();
                    ctx.moveTo(0, y);
                    ctx.lineTo(width, y);
                    ctx.stroke();
                }

                const step = width / (chart.count - 1);
                for (const m of root.metrics) {
                    const series = root.history[m.key] ?? [];
                    if (series.length < 2)
                        continue;
                    ctx.beginPath();
                    ctx.lineWidth = 2;
                    ctx.lineJoin = "round";
                    ctx.lineCap = "round";
                    ctx.strokeStyle = Colours.palette[`term${root.metrics.indexOf(m) + 1}`];
                    // Right-align a still-filling series
                    const offset = chart.count - series.length;
                    series.forEach((value, i) => {
                        const x = (offset + i) * step;
                        const y = height - value * height;
                        if (i === 0)
                            ctx.moveTo(x, y);
                        else
                            ctx.lineTo(x, y);
                    });
                    ctx.stroke();
                }
            }

            Connections {
                target: root

                function onHistoryChanged(): void {
                    chart.requestPaint();
                }
            }

            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()
            onVisibleChanged: {
                if (visible)
                    requestPaint();
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            Repeater {
                model: root.metrics

                RowLayout {
                    required property var modelData
                    required property int index

                    spacing: Tokens.spacing.extraSmall

                    StyledRect {
                        implicitWidth: 8
                        implicitHeight: 8
                        radius: Tokens.rounding.full
                        color: Colours.palette[`term${index + 1}`]
                    }

                    StyledText {
                        text: modelData.label
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.label.small
                    }
                }
            }
        }
    }
}
