// Quick-info dashboard adapted from Utumno (MIT, Copyright 2026 Daniel Azevedo).
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "theme"

MenuWindow {
    id: dash

    required property BarStatus status
    required property Weather weather
    required property CmusControl cmus

    signal musicPickerRequested(var screen)
    signal networkRequested
    signal lockRequested(var screen)
    signal logoutRequested(var screen)
    signal rebootRequested(var screen)
    signal poweroffRequested(var screen)

    property var targetScreen: Qt.application.screens[0]
    property string tempText: "N/A"
    property int diskPercent: 0
    property string fallbackNetKind: "offline"
    property string fallbackNetLabel: "Network configuration"

    readonly property string font: "JetBrainsMono Nerd Font"
    readonly property int fsize: 13
    readonly property color cardColor: Colors.blend(Colors.bg, "#ffffff", 0.04)
    readonly property color cardHoverColor: Colors.blend(Colors.bg, "#ffffff", 0.08)
    readonly property color mutedLabel: Colors.blend(Colors.muted, Colors.fgDark, 0.48)

    readonly property string netIcon: {
        if (status.wired)
            return "󰈀";
        if (status.wifi || status.networkDevice)
            return "󰖩";
        return fallbackNetKind === "wifi" ? "󰖩" : fallbackNetKind === "wired" ? "󰈀" : "󰤮";
    }

    readonly property string netLabel: {
        let label = "";
        if (status.wired) {
            const ifc = status.networkDevice?.name || "";
            label = ifc ? "Connected (" + ifc + ")" : "Connected (wired)";
        } else if (status.wifi) {
            label = "Connected to " + status.wifi.name;
        } else if (status.networkDevice) {
            label = "Connected (Wi-Fi)";
        } else {
            label = fallbackNetLabel;
        }
        return label.length > 34 ? label.slice(0, 32) + "…" : label;
    }

    screen: targetScreen
    x: targetScreen.virtualX + 10
    y: targetScreen.virtualY + 58
    width: Math.min(460, targetScreen.width - 20)
    height: mainCol.implicitHeight + 32
    title: "ATG Dashboard"

    function open(output: var): void {
        if (visible)
            return;
        if (output)
            targetScreen = output;
        if (weather.summary === "☁ —" || weather.summary === "…")
            weather.refresh();
        refreshAll();
        showMenu();
        raise();
        panelBox.forceActiveFocus();
    }

    function toggle(output: var): void {
        if (visible)
            hide();
        else
            open(output);
    }

    function refreshAll(): void {
        status.refresh();
        if (!tempProc.running)
            tempProc.running = true;
        if (!diskProc.running)
            diskProc.running = true;
        if (!status.networkDevice && !netProc.running)
            netProc.running = true;
        cmus.refresh();
    }

    Process {
        id: tempProc
        command: ["sh", "-c",
            'command -v sensors >/dev/null 2>&1 && t=$(sensors 2>/dev/null | grep -m1 -E "Package id 0|Tctl|Tdie" | grep -oE "[0-9]+\\.[0-9]+" | head -1); ' +
            'if [ -z "$t" ]; then z=$(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null); [ -n "$z" ] && t=$(( z / 1000 )); fi; ' +
            'printf "%s\\n" "$t"'
        ]
        stdout: SplitParser {
            onRead: line => {
                const t = line.trim();
                dash.tempText = t !== "" ? Math.round(parseFloat(t)) + "°C" : "N/A";
            }
        }
    }

    Process {
        id: diskProc
        command: ["sh", "-c", "df --output=pcent / | tail -1 | tr -d '% '"]
        stdout: SplitParser {
            onRead: line => {
                const v = parseInt(line.trim());
                dash.diskPercent = Number.isNaN(v) ? 0 : v;
            }
        }
    }

    Process {
        id: netProc
        command: ["sh", "-c",
            'for i in /sys/class/net/*; do ifc=$(basename "$i"); [ "$ifc" = "lo" ] && continue; [ -d "$i/wireless" ] && continue; [ -e "$i/device" ] || continue; ' +
            'if [ -f "$i/carrier" ] && [ "$(cat "$i/carrier" 2>/dev/null)" = "1" ]; then echo "wired|Connected ($ifc)"; exit 0; fi; done; ' +
            'for i in /sys/class/net/*; do ifc=$(basename "$i"); if [ -d "$i/wireless" ]; then ' +
            'ssid=$(iw dev "$ifc" link 2>/dev/null | grep "SSID:" | head -1 | cut -d: -f2-); ssid="${ssid# }"; ' +
            'if [ -n "$ssid" ]; then echo "wifi|Connected to $ssid"; exit 0; fi; fi; done; ' +
            'echo "offline|Network configuration"'
        ]
        stdout: SplitParser {
            onRead: line => {
                const parts = line.trim().split("|");
                dash.fallbackNetKind = parts[0] || "offline";
                dash.fallbackNetLabel = parts.length > 1 ? parts[1] : "Network configuration";
            }
        }
    }

    Timer {
        interval: 2000
        running: dash.visible
        repeat: true
        onTriggered: dash.refreshAll()
    }

    IpcHandler {
        target: "dashboard"
        function toggle(): void { dash.toggle(Qt.application.screens[0]); }
        function open(): void { dash.open(Qt.application.screens[0]); }
        function close(): void { dash.hide(); }
    }

    component StatCard: Rectangle {
        id: statCard

        required property string icon
        required property color iconColor
        required property string value
        required property string label

        Layout.fillWidth: true
        implicitHeight: 78
        radius: 8
        color: dash.cardColor

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 2

            Text {
                text: statCard.icon
                textFormat: Text.PlainText
                font.family: dash.font
                font.pixelSize: 20
                color: statCard.iconColor
                Layout.alignment: Qt.AlignHCenter
            }

            Text {
                text: statCard.value
                textFormat: Text.PlainText
                font.family: dash.font
                font.pixelSize: dash.fsize + 1
                font.bold: true
                color: Colors.fgDark
                Layout.alignment: Qt.AlignHCenter
            }

            Text {
                text: statCard.label
                textFormat: Text.PlainText
                font.family: dash.font
                font.pixelSize: dash.fsize - 3
                color: dash.mutedLabel
                Layout.alignment: Qt.AlignHCenter
            }
        }
    }

    component TransportButton: Item {
        id: transportBtn

        required property string icon
        property int iconSize: 18
        signal clicked

        implicitWidth: 24
        implicitHeight: 24

        Accessible.role: Accessible.Button
        Accessible.onPressAction: clicked()

        Text {
            anchors.centerIn: parent
            text: transportBtn.icon
            textFormat: Text.PlainText
            font.family: dash.font
            font.pixelSize: transportBtn.iconSize
            color: btnHover.hovered ? Colors.magenta : Colors.fgDark
        }

        HoverHandler { id: btnHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: transportBtn.clicked() }
    }

    component SessionCard: Rectangle {
        id: sessCard

        required property string icon
        required property string label
        required property color accent
        property real hoverStrength: 0.20
        signal clicked

        Layout.fillWidth: true
        implicitHeight: 64
        radius: 8
        color: sessHover.hovered ? Colors.blend(Colors.bg, sessCard.accent, sessCard.hoverStrength) : dash.cardColor

        Accessible.role: Accessible.Button
        Accessible.name: sessCard.label
        Accessible.onPressAction: sessCard.clicked()

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 4

            Text {
                text: sessCard.icon
                textFormat: Text.PlainText
                font.family: dash.font
                font.pixelSize: 20
                color: sessCard.accent
                Layout.alignment: Qt.AlignHCenter
            }

            Text {
                text: sessCard.label
                textFormat: Text.PlainText
                font.family: dash.font
                font.pixelSize: dash.fsize - 2
                color: Colors.fgDark
                Layout.alignment: Qt.AlignHCenter
            }
        }

        HoverHandler { id: sessHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: sessCard.clicked() }
    }

    Rectangle {
        id: panelBox

        anchors.fill: parent
        radius: Colors.windowRadius
        color: Colors.bg
        border.color: Colors.muted
        border.width: 1
        focus: true

        Keys.onEscapePressed: dash.hide()

        ColumnLayout {
            id: mainCol

            anchors.fill: parent
            anchors.margins: 16
            spacing: 10

            // System cards: CPU, RAM, TEMP, DISK
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                StatCard {
                    icon: ""
                    iconColor: Colors.yellow
                    value: (dash.status.cpu >= 0 ? dash.status.cpu : 0) + "%"
                    label: "CPU"
                }

                StatCard {
                    icon: ""
                    iconColor: Colors.cyanAccent
                    value: (dash.status.memory >= 0 ? dash.status.memory : 0) + "%"
                    label: "RAM"
                }

                StatCard {
                    icon: "󰔏"
                    iconColor: Colors.red
                    value: dash.tempText
                    label: "TEMP"
                }

                StatCard {
                    icon: "󰋊"
                    iconColor: Colors.blue
                    value: dash.diskPercent + "%"
                    label: "DISK"
                }
            }

            // Weather
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 56
                radius: 8
                color: dash.cardColor

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 12

                    Text {
                        text: "󰖐"
                        textFormat: Text.PlainText
                        font.family: dash.font
                        font.pixelSize: 22
                        color: Colors.blue
                    }

                    Text {
                        Layout.fillWidth: true
                        text: dash.weather.details
                        textFormat: Text.PlainText
                        font.family: dash.font
                        font.pixelSize: dash.fsize
                        color: Colors.fgDark
                        elide: Text.ElideRight
                    }
                }
            }

            // cmus controls
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 56
                radius: 8
                color: dash.cardColor

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 10

                    Text {
                        text: "󰎈"
                        textFormat: Text.PlainText
                        font.family: dash.font
                        font.pixelSize: 22
                        color: Colors.magenta
                    }

                    RowLayout {
                        visible: dash.cmus.running
                        Layout.fillWidth: true
                        spacing: 10

                        Text {
                            Layout.fillWidth: true
                            text: dash.cmus.track
                            textFormat: Text.PlainText
                            font.family: dash.font
                            font.pixelSize: dash.fsize
                            color: Colors.fgDark
                            elide: Text.ElideRight
                        }

                        RowLayout {
                            spacing: 2

                            TransportButton {
                                icon: "󰑟"
                                iconSize: 16
                                Accessible.name: "Previous album"
                                onClicked: dash.cmus.skipAlbum(-1)
                            }

                            TransportButton {
                                icon: "󰒮"
                                Accessible.name: "Previous track"
                                onClicked: dash.cmus.prev()
                            }

                            TransportButton {
                                icon: dash.cmus.status === "playing" ? "󰏤" : "󰐊"
                                Accessible.name: "Play or pause"
                                onClicked: dash.cmus.togglePlay()
                            }

                            TransportButton {
                                icon: "󰒭"
                                Accessible.name: "Next track"
                                onClicked: dash.cmus.next()
                            }

                            TransportButton {
                                icon: "󰈑"
                                iconSize: 16
                                Accessible.name: "Next album"
                                onClicked: dash.cmus.skipAlbum(1)
                            }
                        }
                    }

                    Item {
                        visible: !dash.cmus.running
                        Layout.fillWidth: true
                        implicitHeight: startRow.implicitHeight

                        Accessible.role: Accessible.Button
                        Accessible.name: "Start cmus"
                        Accessible.onPressAction: dash.cmus.startHeadless()

                        RowLayout {
                            id: startRow
                            anchors.fill: parent
                            spacing: 8

                            Text {
                                text: "󰐊"
                                textFormat: Text.PlainText
                                font.family: dash.font
                                font.pixelSize: 16
                                color: startHover.hovered ? Colors.magenta : Colors.fgDark
                            }

                            Text {
                                text: "Start cmus"
                                textFormat: Text.PlainText
                                font.family: dash.font
                                font.pixelSize: dash.fsize
                                color: startHover.hovered ? Colors.magenta : Colors.fgDark
                            }

                            Item { Layout.fillWidth: true }
                        }

                        HoverHandler { id: startHover; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: dash.cmus.startHeadless() }
                    }

                    TransportButton {
                        icon: "󰍉"
                        iconSize: 16
                        Accessible.name: "Browse albums"
                        onClicked: {
                            const output = dash.targetScreen;
                            dash.hide();
                            Qt.callLater(() => dash.musicPickerRequested(output));
                        }
                    }
                }
            }

            // Network (nmtui)
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 56
                radius: 8
                color: netHover.hovered ? dash.cardHoverColor : dash.cardColor

                Accessible.role: Accessible.Button
                Accessible.name: dash.netLabel
                Accessible.onPressAction: {
                    dash.hide();
                    dash.networkRequested();
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 12

                    Text {
                        text: dash.netIcon
                        textFormat: Text.PlainText
                        font.family: dash.font
                        font.pixelSize: 22
                        color: Colors.fgDark
                    }

                    Text {
                        Layout.fillWidth: true
                        text: dash.netLabel
                        textFormat: Text.PlainText
                        font.family: dash.font
                        font.pixelSize: dash.fsize
                        color: Colors.fgDark
                        elide: Text.ElideRight
                    }
                }

                HoverHandler { id: netHover; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: {
                        dash.hide();
                        dash.networkRequested();
                    }
                }
            }

            // Session actions
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                SessionCard {
                    icon: "󰌾"
                    label: "Lock"
                    accent: Colors.blue
                    onClicked: {
                        const output = dash.targetScreen;
                        dash.hide();
                        dash.lockRequested(output);
                    }
                }

                SessionCard {
                    icon: "󰍃"
                    label: "Log Out"
                    accent: Colors.muted
                    hoverStrength: 0.50
                    onClicked: {
                        const output = dash.targetScreen;
                        dash.hide();
                        dash.logoutRequested(output);
                    }
                }

                SessionCard {
                    icon: "󰑓"
                    label: "Reboot"
                    accent: Colors.yellow
                    onClicked: {
                        const output = dash.targetScreen;
                        dash.hide();
                        dash.rebootRequested(output);
                    }
                }

                SessionCard {
                    icon: "󰐥"
                    label: "Power Off"
                    accent: Colors.red
                    onClicked: {
                        const output = dash.targetScreen;
                        dash.hide();
                        dash.poweroffRequested(output);
                    }
                }
            }
        }
    }
}
