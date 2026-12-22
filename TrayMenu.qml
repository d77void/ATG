import QtQuick
import Quickshell
import "theme"

// Menu of a tray icon. Submenus replace the list, with an entry to go back.
MenuWindow {
    id: menu

    property var targetScreen: Qt.application.screens[0]
    property real center: 0
    property var path: []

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
        path = [item.menu];
        showMenu();
        box.forceActiveFocus();
    }

    onVisibleChanged: if (!visible) path = []

    QsMenuOpener {
        id: opener
        menu: menu.path.length ? menu.path[menu.path.length - 1] : null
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
        radius: 12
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
                    visible: menu.path.length > 1
                    label: "‹ Back"
                    onChosen: menu.path = menu.path.slice(0, -1)
                }

                Repeater {
                    model: opener.children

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
                                        menu.path = menu.path.concat([row.modelData]);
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
