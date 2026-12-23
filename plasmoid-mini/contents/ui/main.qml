import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.ksysguard.sensors as Sensors

// One flat row: mode toggle, VRAM, RAM. Memory comes from ksystemstats, so
// nothing is spawned for it; only the tiny mode read below polls.
PlasmoidItem {
    id: root

    readonly property string cli: "$HOME/.local/bin/cachy-mode"
    readonly property string stateCmd: 'cat "$HOME/.local/state/cachy-mode/mode"; systemctl --user is-active cachy-mode-auto.service'
    readonly property real gib: 1073741824
    property string mode: "dev"
    property bool auto: false
    property string pending: ""
    readonly property bool gaming: (pending || mode) === "gaming"

    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Plasmoid.status: PlasmaCore.Types.ActiveStatus
    Plasmoid.icon: gaming ? "input-gaming" : "applications-development"
    preferredRepresentation: fullRepresentation
    toolTipMainText: gaming ? "Gaming mode" : "Dev mode"
    toolTipSubText: "Click the icon to switch"

    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: "Force Gaming (stops ComfyUI jobs)"
            icon.name: "process-stop"
            onTriggered: root.switchTo("gaming", "--force")
        },
        PlasmaCore.Action {
            text: "Auto-switch for Steam games"
            checkable: true
            checked: root.auto
            onTriggered: root.run("auto " + (root.auto ? "off" : "on"))
        }
    ]

    function run(args) { exec.connectSource(`${cli} ${args}`) }
    function refresh() { exec.connectSource(stateCmd) }
    function switchTo(target, extra) {
        if (pending) return
        pending = target
        run(target + (extra ? " " + extra : ""))
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            if (source === root.stateCmd) {
                const lines = data.stdout.trim().split("\n")
                if (lines.length > 1) root.mode = lines[0]
                root.auto = lines[lines.length - 1] === "active"
            } else {
                root.pending = ""   // a blocked switch notifies and leaves the mode as it was
                root.refresh()
            }
        }
    }

    Timer {
        interval: 3000
        running: true; repeat: true; triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Sensors.Sensor { id: vramUsed;  sensorId: "gpu/gpu0/usedVram";     updateRateLimit: 2000 }
    Sensors.Sensor { id: vramTotal; sensorId: "gpu/gpu0/totalVram" }
    Sensors.Sensor { id: ramUsed;   sensorId: "memory/physical/used";  updateRateLimit: 2000 }
    Sensors.Sensor { id: ramTotal;  sensorId: "memory/physical/total" }

    component Meter: ColumnLayout {
        id: meter
        property string label
        property real used
        property real total
        readonly property real ratio: total > 0 ? Math.min(1, used / total) : 0
        spacing: 2
        Layout.alignment: Qt.AlignVCenter

        RowLayout {
            spacing: 5
            PlasmaComponents3.Label {
                text: meter.label
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                font.letterSpacing: 0.5
                opacity: 0.5
            }
            PlasmaComponents3.Label {
                id: usedLabel
                text: (meter.used / root.gib).toFixed(1)
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
                horizontalAlignment: Text.AlignRight
                Layout.minimumWidth: digits.width
                TextMetrics { id: digits; font: usedLabel.font; text: "00.0" }
            }
            PlasmaComponents3.Label {
                text: "/" + Math.round(meter.total / root.gib)
                font.pixelSize: Kirigami.Theme.smallFont.pixelSize
                font.features: { "tnum": 1 }
                opacity: 0.5
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 2
            radius: 1
            color: Qt.rgba(Kirigami.Theme.textColor.r, Kirigami.Theme.textColor.g, Kirigami.Theme.textColor.b, 0.14)
            Rectangle {
                height: parent.height
                radius: 1
                width: parent.width * meter.ratio
                color: meter.ratio >= 0.95 ? Kirigami.Theme.negativeTextColor
                     : meter.ratio >= 0.85 ? Kirigami.Theme.neutralTextColor
                     : Kirigami.Theme.textColor
                Behavior on width { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }
            }
        }
    }

    fullRepresentation: Item {
        Layout.minimumWidth: row.implicitWidth
        Layout.preferredWidth: row.implicitWidth
        Layout.minimumHeight: row.implicitHeight
        Layout.fillHeight: true

        RowLayout {
            id: row
            anchors.verticalCenter: parent.verticalCenter
            spacing: Kirigami.Units.largeSpacing

            MouseArea {
                implicitWidth: Kirigami.Units.iconSizes.smallMedium
                implicitHeight: implicitWidth
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                enabled: !root.pending
                onClicked: root.switchTo(root.gaming ? "dev" : "gaming")
                Kirigami.Icon {
                    anchors.fill: parent
                    source: Qt.resolvedUrl(`../icons/${root.gaming ? "gaming" : "dev"}.svg`)
                    isMask: true
                    color: root.gaming ? "#f472b6" : "#38bdf8"
                    opacity: root.pending ? 0.4 : (parent.containsMouse ? 1 : 0.85)
                    Behavior on color { ColorAnimation { duration: 250 } }
                }
            }
            Meter { label: "VRAM"; used: vramUsed.value || 0; total: vramTotal.value || 0 }
            Meter { label: "RAM"; used: ramUsed.value || 0; total: ramTotal.value || 0 }
        }
    }
}
