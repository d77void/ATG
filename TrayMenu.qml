import QtQuick
import Quickshell
import Quickshell.Io
import "theme"

// Menu of a tray icon. Submenus replace the list, with an entry to go back.
MenuWindow {
    id: menu

    property var targetScreen: Qt.application.screens[0]
    property real center: 0
    // One opener per open level, from the icon's own menu to the current
    // submenu. The parents have to stay open: closing one frees its entries,
    // and the submenu with them.
    property var levels: []
    readonly property var current: levels.length ? levels[levels.length - 1] : null

    screen: targetScreen
    x: Math.max(targetScreen.virtualX + 10, Math.min(targetScreen.virtualX + center - width / 2,
        targetScreen.virtualX + targetScreen.width - width - 10))
    y: targetScreen.virtualY + 56
    width: 260
    height: Math.min(entries.implicitHeight + 16, targetScreen.height - 72)
    title: "ATG Tray Menu"

    function openFor(item: var, output: var, position: real): void {
        targetScreen = output;
        center = position;
        reset();
        enter(item.menu);
        showMenu();
        box.forceActiveFocus();
    }

    function enter(handle: var): void {
        levels = levels.concat([level.createObject(menu, { menu: handle })]);
    }

    function back(): void {
        const last = current;
        levels = levels.slice(0, -1);
        last.destroy();
    }

    function reset(): void {
        const old = levels;
        levels = [];
        for (let i = old.length - 1; i >= 0; i--)
            old[i].destroy();
    }

    onVisibleChanged: if (!visible) reset()

    // An application that quits takes its menu with it.
    readonly property bool alive: current !== null && current.menu !== null
    onAliveChanged: if (visible && !alive) Qt.callLater(hide)

    Component {
        id: level
        QsMenuOpener {}
    }

    component Entry: Rectangle {
        property string label: ""
        property string mark: ""
        property bool active: true
        signal chosen

        width: entries.width
        height: 30
        radius: 6
        color: active && entryHover.hovered ? Colors.bgHighlight : "transparent"
        opacity: active ? 1 : 0.45

        Text {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 28
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            text: parent.label
            textFormat: Text.PlainText
            color: Colors.fg
            font.family: "monospace"
            font.pixelSize: 13
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: parent.mark
            color: Colors.magenta
            font.pixelSize: 13
        }
        HoverHandler { id: entryHover }
        TapHandler { enabled: parent.active; onTapped: parent.chosen() }
    }

    function pressedAt(x: real, y: real): void {
        const output = Qt.application.screens.find(output => {
            const scale = output.devicePixelRatio;
            return x >= output.virtualX && x < output.virtualX + output.width * scale
                && y >= output.virtualY && y < output.virtualY + output.height * scale;
        });
        if (!output)
            return;
        const left = output.virtualX + (x - output.virtualX) / output.devicePixelRatio;
        const top = output.virtualY + (y - output.virtualY) / output.devicePixelRatio;
        const inMenu = left >= menu.x && left < menu.x + menu.width
            && top >= menu.y && top < menu.y + menu.height;
        // The bar's clicks reach the MouseArea below.
        const inBar = left >= output.virtualX + 10 && left < output.virtualX + output.width - 10
            && top >= output.virtualY + 8 && top < output.virtualY + 48;
        if (!inMenu && !inBar)
            hide();
    }

    // Clicks on the desktop and on other programs' windows.
    Process {
        command: [Quickshell.shellPath("atg-ewmh"), "presses"]
        running: menu.visible
        stderr: SplitParser { onRead: line => console.warn(line) }
        stdout: SplitParser {
            onRead: line => {
                const point = line.split(" ").map(Number);
                if (menu.visible)
                    menu.pressedAt(point[0], point[1]);
            }
        }
    }

    // While a popup is open Qt sends it the clicks made on the bar too.
    MouseArea {
        anchors.fill: parent
        anchors.margins: -32000
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => {
            const point = mapToItem(box, mouse.x, mouse.y);
            if (!box.contains(point))
                menu.hide();
        }
    }

    Rectangle {
        id: box

        anchors.fill: parent
        radius: Colors.windowRadius
        color: Colors.bgDark
        border.color: Colors.magenta
        focus: true
        Keys.onEscapePressed: menu.hide()

        Flickable {
            anchors.fill: parent
            anchors.margins: 8
            clip: true
            contentHeight: entries.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: entries
                width: parent.width

                Entry {
                    visible: menu.levels.length > 1
                    label: "‹ Back"
                    onChosen: menu.back()
                }

                Repeater {
                    model: menu.current ? menu.current.children : null

                    Loader {
                        id: row
                        required property var modelData
                        sourceComponent: modelData.isSeparator ? line : action

                        Component {
                            id: line
                            Item {
                                width: entries.width
                                height: 9
                                Rectangle { anchors.centerIn: parent; width: parent.width - 12; height: 1; color: Colors.bgHighlight }
                            }
                        }
                        Component {
                            id: action
                            Entry {
                                label: row.modelData.text
                                active: row.modelData.enabled
                                mark: row.modelData.hasChildren ? "›" : row.modelData.checkState === Qt.Checked ? "✓" : ""
                                onChosen: {
                                    if (row.modelData.hasChildren) {
                                        menu.enter(row.modelData);
                                    } else {
                                        row.modelData.triggered();
                                        menu.hide();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
