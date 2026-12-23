import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.ksysguard.sensors as Sensors
import org.kde.quickcharts as Charts

// Tray dashboard. Mode, VRAM and services come from `cachy-mode status --json`; live CPU, GPU and RAM from ksystemstats.
PlasmoidItem {
    id: root

    readonly property string cli: "$HOME/.local/bin/cachy-mode"
    property var st: ({})
    property string pending: ""          // mode being switched to, for instant UI feedback
    readonly property bool gaming: pending ? pending === "gaming" : st.mode === "gaming"
    property var ops: ({})               // running commands: name -> { cmd, on, done }; kept until the next status arrives
    readonly property bool comfyLoaded: (st.vram ?? []).some(p => p.name === "ComfyUI")

    // Mode palettes: gaming = violet→magenta, dev = sky→teal
    readonly property color accentA: gaming ? "#7c3aed" : "#0284c7"
    readonly property color accentB: gaming ? "#db2777" : "#0d9488"
    readonly property var segColors: ["#a78bfa", "#38bdf8", "#34d399", "#fbbf24", "#f472b6", "#fb923c", "#a3e635", "#22d3ee"]

    Plasmoid.icon: gaming ? "input-gaming" : "applications-development"
    Plasmoid.status: PlasmaCore.Types.ActiveStatus
    // Bright monochrome tray icon, tinted like the other tray entries
    compactRepresentation: MouseArea {
        hoverEnabled: true
        onClicked: root.expanded = !root.expanded
        Kirigami.Icon {
            anchors.fill: parent
            source: root.icon(root.gaming ? "gaming" : "dev")
            isMask: true
            color: Kirigami.Theme.textColor
            active: parent.containsMouse
        }
    }
    toolTipMainText: gaming ? "Gaming mode" : "Dev mode"
    toolTipSubText: st.gpu ? `VRAM ${gb(st.gpu.used)} / ${gb(st.gpu.total)} GB · ${Math.round(st.gpu.temp)}°C` : ""

    function icon(mode) { return Qt.resolvedUrl(`../icons/${mode}.svg`) }
    function gb(mb) { return (mb / 1024).toFixed(1) }
    function size(mb) { return mb < 1000 ? `${mb} MB` : `${gb(mb)} GB` }
    function fade(alpha) { const c = Kirigami.Theme.textColor; return Qt.rgba(c.r, c.g, c.b, alpha) }
    function segColor(proc, i) { return proc.name === "Driver / other" ? fade(0.35) : segColors[i % segColors.length] }
    function run(args) { exec.connectSource(`${cli} ${args}`) }
    function refresh() { run("status --json") }
    function start(name, args, on) {
        ops = Object.assign({}, ops, { [name]: { cmd: `${cli} ${args}`, on: on, done: false } })
        run(args)
    }
    function switchTo(mode, extra) {
        if (pending || (mode === st.mode && !extra)) return
        pending = mode
        run(mode + (extra ? " " + extra : ""))
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            if (source.endsWith("status --json")) {
                try { root.st = JSON.parse(data.stdout) } catch (e) { return }
                const left = {}
                for (const n in root.ops) if (!root.ops[n].done) left[n] = root.ops[n]
                root.ops = left
                return
            }
            const next = Object.assign({}, root.ops)
            const name = Object.keys(next).find(n => next[n].cmd === source)
            if (name) next[name] = Object.assign({}, next[name], { done: true })
            else root.pending = ""
            root.ops = next
            root.refresh()
        }
    }

    Timer {
        interval: root.expanded ? 2000 : 15000
        running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.refresh()
    }

    // Load runs all the time, so the charts have history when the popup opens
    Live { id: cpuLoad; sensorId: "cpu/all/usage"; enabled: true }
    Live { id: gpuLoad; sensorId: "gpu/gpu0/usage"; enabled: true }
    component History: Charts.HistoryProxySource { maximumHistory: 60; interval: 2000; fillMode: Charts.HistoryProxySource.FillFromEnd }
    History { id: cpuHistory; source: Charts.SingleValueSource { value: cpuLoad.num } }
    History { id: gpuHistory; source: Charts.SingleValueSource { value: gpuLoad.num } }

    // ── reusable pieces ────────────────────────────────────────────────
    component Tile: Rectangle {
        radius: 12
        color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.05)
        border.width: 1
        border.color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.07)
    }
    component Caption: PlasmaComponents3.Label {
        font.pixelSize: Kirigami.Theme.smallFont.pixelSize
        font.capitalization: Font.AllUppercase
        font.letterSpacing: 1
        opacity: 0.55
    }
    component Num: PlasmaComponents3.Label {
        font.weight: Font.DemiBold
        font.features: { "tnum": 1 }
    }
    component Live: Sensors.Sensor {
        enabled: root.expanded
        updateRateLimit: 1000
        readonly property real num: Number(value) || 0
    }
    component Track: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 8; radius: 4
        color: root.fade(0.08)
    }
    component Accent: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: root.accentA; Behavior on color { ColorAnimation { duration: 400 } } }
        GradientStop { position: 1; color: root.accentB; Behavior on color { ColorAnimation { duration: 400 } } }
    }
    // Load now and over the last two minutes; `detail` holds the other readings
    component LoadTile: Tile {
        id: tile
        property string caption
        property string detail
        property Charts.HistoryProxySource history
        property real load
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: Kirigami.Units.gridUnit * 6.5
        clip: true
        Charts.LineChart {
            anchors { fill: parent; topMargin: parent.height * 0.5; margins: 1 }
            valueSources: tile.history
            colorSource: Charts.SingleValueSource { value: root.accentB }
            yRange { from: 0; to: 100; automatic: false }
            direction: Charts.XYChart.ZeroAtEnd
            lineWidth: 2; fillOpacity: 0.25; interpolate: true
        }
        ColumnLayout {
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Kirigami.Units.largeSpacing }
            spacing: 0
            RowLayout {
                Caption { Layout.fillWidth: true; text: tile.caption }
                PlasmaComponents3.Label { text: tile.detail; opacity: 0.7; font.features: { "tnum": 1 } }
            }
            Num { text: `${Math.round(tile.load)} %`; font.pixelSize: Kirigami.Theme.defaultFont.pixelSize * 1.7 }
        }
    }
    // One labelled switch; `name` is its key in root.ops, `args` the CLI command that on/off is added to
    component Toggle: RowLayout {
        id: toggle
        property string name
        property string label
        property string note
        property string args
        property bool on
        property bool allowed: true
        readonly property var op: root.ops[name]
        PlasmaComponents3.Label { text: toggle.label; font.weight: Font.DemiBold }
        PlasmaComponents3.Label {
            Layout.fillWidth: true
            text: toggle.op ? (toggle.op.on ? "Starting…" : "Stopping…") : toggle.note
            elide: Text.ElideRight; opacity: 0.55
            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
        }
        PlasmaComponents3.Switch {
            checked: toggle.op ? toggle.op.on : toggle.on
            enabled: toggle.allowed && !toggle.op && !root.pending
            onToggled: {
                root.start(toggle.name, `${toggle.args} ${checked ? "on" : "off"}`, checked)
                checked = Qt.binding(() => toggle.op ? toggle.op.on : toggle.on)  // a click breaks the binding
            }
        }
    }

    fullRepresentation: Flickable {  // scrolls when the popup is shorter than the content
        contentHeight: col.implicitHeight + Kirigami.Units.largeSpacing * 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Layout.preferredWidth: Kirigami.Units.gridUnit * 22
        Layout.minimumWidth: Kirigami.Units.gridUnit * 20
        Layout.preferredHeight: contentHeight

        // The system tray gives all its popups one saved size and ignores the hints above. So grow the
        // window to fit while this widget shows, and give the old height back before Plasma saves it.
        readonly property var popup: Window.window
        readonly property bool shown: root.expanded && !!popup && popup.visible
        property real trayHeight: 0
        function fit() {
            if (shown) popup.height = Math.min(popup.maximumHeight, Math.max(trayHeight, popup.height - height + contentHeight))
        }
        onContentHeightChanged: Qt.callLater(fit)
        onHeightChanged: Qt.callLater(fit)  // the item follows the window a frame later; correct the height then
        onShownChanged: {
            if (shown) { trayHeight = popup.height; Qt.callLater(fit) }
            else if (popup && trayHeight > 0) popup.height = trayHeight
        }

        Live { id: cpuTemp; sensorId: "cpu/all/averageTemperature" }
        Live { id: gpuTemp; sensorId: "gpu/gpu0/temperature" }
        Live { id: gpuPower; sensorId: "gpu/gpu0/power" }
        Live { id: ramUsed; sensorId: "memory/physical/used" }
        Live { id: ramTotal; sensorId: "memory/physical/total" }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Kirigami.Units.largeSpacing }
            spacing: Kirigami.Units.largeSpacing

            // ── mode and switch ────────────────────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: hero.implicitHeight + Kirigami.Units.gridUnit
                radius: 16
                gradient: Accent {}

                RowLayout {
                    id: hero
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Kirigami.Units.gridUnit * 0.8 }
                    spacing: Kirigami.Units.largeSpacing

                    ColumnLayout {
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                        spacing: 0
                        PlasmaComponents3.Label {
                            text: root.gaming ? "Gaming" : "Dev"
                            color: "white"
                            font.pixelSize: Kirigami.Theme.defaultFont.pixelSize * 1.7
                            font.weight: Font.Bold
                        }
                        PlasmaComponents3.Label {
                            text: root.pending ? "switching…" : (root.st.profile ?? "") + (root.st.auto_triggered ? " · auto" : "")
                            color: "white"; opacity: 0.85
                            font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                        }
                    }

                    Rectangle {
                        id: seg
                        Layout.fillWidth: true
                        implicitHeight: Kirigami.Units.gridUnit * 2.2
                        radius: height / 2
                        color: Qt.rgba(0, 0, 0, 0.22)
                        Rectangle {
                            width: parent.width / 2 - 6; height: parent.height - 6
                            y: 3; x: root.gaming ? 3 : parent.width / 2 + 3
                            radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.25)
                            Behavior on x { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
                        }
                        Repeater {
                            model: [{ mode: "gaming", label: "Gaming" }, { mode: "dev", label: "Dev" }]
                            MouseArea {
                                id: half
                                required property var modelData
                                required property int index
                                readonly property bool on: (modelData.mode === "gaming") === root.gaming
                                x: index * seg.width / 2; width: seg.width / 2; height: seg.height
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                enabled: !root.pending
                                onClicked: root.switchTo(modelData.mode)
                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: Kirigami.Units.smallSpacing
                                    opacity: half.on || half.containsMouse ? 1 : 0.7
                                    Kirigami.Icon {
                                        source: root.icon(half.modelData.mode)
                                        implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth
                                        isMask: true; color: "white"
                                    }
                                    PlasmaComponents3.Label { text: half.modelData.label; color: "white"; font.weight: Font.DemiBold }
                                }
                            }
                        }
                    }
                }
            }

            // ── busy / game banners ────────────────────────────────────
            Kirigami.InlineMessage {
                Layout.fillWidth: true
                visible: (root.st.comfy_queue ?? 0) > 0 && !root.gaming
                type: Kirigami.MessageType.Warning
                text: `ComfyUI has ${root.st.comfy_queue} job(s) queued. Gaming waits for them.`
                actions: [ Kirigami.Action {
                    text: "Force"; icon.name: "process-stop"
                    onTriggered: root.switchTo("gaming", "--force")
                } ]
            }
            Kirigami.InlineMessage {
                Layout.fillWidth: true
                visible: !!root.st.game
                type: Kirigami.MessageType.Positive
                icon.source: root.icon("gaming")
                text: root.st.game ? `Playing ${root.st.game.name}` : ""
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                LoadTile { caption: "CPU"; load: cpuLoad.num; history: cpuHistory; detail: `${Math.round(cpuTemp.num)} °C` }
                LoadTile { caption: "GPU"; load: gpuLoad.num; history: gpuHistory; detail: `${Math.round(gpuTemp.num)} °C  ·  ${Math.round(gpuPower.num)} W` }
            }

            // ── RAM, then VRAM with every process that holds some ──────
            Tile {
                Layout.fillWidth: true
                implicitHeight: mem.implicitHeight + Kirigami.Units.largeSpacing * 2
                ColumnLayout {
                    id: mem
                    anchors { fill: parent; margins: Kirigami.Units.largeSpacing }
                    spacing: Kirigami.Units.smallSpacing
                    readonly property var procs: root.st.vram ?? []
                    readonly property real gib: 1073741824

                    RowLayout {
                        PlasmaComponents3.Label { Layout.fillWidth: true; text: "RAM"; opacity: 0.6 }
                        Num { text: `${(ramUsed.num / mem.gib).toFixed(1)} / ${(ramTotal.num / mem.gib).toFixed(1)} GB` }
                    }
                    Track {
                        Rectangle {
                            height: parent.height; radius: 4
                            width: parent.width * Math.min(1, ramUsed.num / Math.max(1, ramTotal.num))
                            gradient: Accent {}
                            Behavior on width { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
                        }
                    }

                    RowLayout {
                        Layout.topMargin: Kirigami.Units.smallSpacing
                        PlasmaComponents3.Label { text: "VRAM"; opacity: 0.6 }
                        Item { Layout.fillWidth: true }
                        PlasmaComponents3.Button {
                            visible: root.comfyLoaded
                            enabled: !root.ops.free
                            text: "Free VRAM"
                            icon.name: "edit-clear-all"
                            onClicked: root.start("free", "free", true)
                            PlasmaComponents3.ToolTip { text: "ComfyUI unloads its models and stays up" }
                        }
                        Num { text: root.st.gpu ? `${root.gb(root.st.gpu.used)} / ${root.gb(root.st.gpu.total)} GB` : "–" }
                    }
                    Track {
                        id: track
                        clip: true
                        Row {
                            anchors.fill: parent
                            spacing: 1
                            Repeater {
                                model: mem.procs
                                Rectangle {
                                    required property var modelData
                                    required property int index
                                    height: track.height; radius: 2
                                    width: Math.max(1, track.width * modelData.mb / Math.max(1, root.st.gpu.total) - 1)
                                    color: root.segColor(modelData, index)
                                }
                            }
                        }
                    }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: Kirigami.Units.gridUnit
                        rowSpacing: 2
                        Repeater {
                            model: mem.procs
                            RowLayout {
                                id: proc
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                spacing: 6
                                Rectangle { implicitWidth: 7; implicitHeight: 7; radius: 3.5; color: root.segColor(proc.modelData, proc.index) }
                                PlasmaComponents3.Label { Layout.fillWidth: true; text: proc.modelData.name; elide: Text.ElideRight; font.pixelSize: Kirigami.Theme.smallFont.pixelSize }
                                PlasmaComponents3.Label { text: root.size(proc.modelData.mb); opacity: 0.6; font.pixelSize: Kirigami.Theme.smallFont.pixelSize; font.features: { "tnum": 1 } }
                            }
                        }
                    }
                }
            }

            // ── switches ───────────────────────────────────────────────
            Tile {
                Layout.fillWidth: true
                implicitHeight: toggles.implicitHeight + Kirigami.Units.largeSpacing * 2
                ColumnLayout {
                    id: toggles
                    anchors { fill: parent; margins: Kirigami.Units.largeSpacing }
                    Repeater {
                        model: (root.st.services ?? []).length
                        Toggle {
                            required property int index
                            readonly property var svc: root.st.services[index] ?? { name: "", active: false }
                            name: svc.name
                            label: ({ "comfyui": "ComfyUI", "comfyui-mcp": "ComfyUI MCP" })[svc.name] ?? svc.name
                            note: root.gaming ? "off in Gaming" : ""
                            args: `unit ${svc.name}`
                            on: svc.active
                            allowed: !root.gaming
                        }
                    }
                    Toggle {
                        visible: !!root.st.companion
                        name: "companion"; label: "Companion"; args: "companion"
                        note: root.st.companion?.state === "unknown" ? `no status from ${root.st.companion.host}` : ""
                        on: root.st.companion?.state === "on"
                    }
                    Toggle {
                        name: "auto"; label: "Auto-switch"; args: "auto"
                        note: "for Steam games"
                        on: !!root.st.auto
                    }
                }
            }
        }
    }
}
