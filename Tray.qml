import QtQuick
import Quickshell.Services.SystemTray
import "theme"

// StatusNotifier icons. Left click activates, middle click runs the secondary
// action, right click opens the menu and the wheel is passed on.
Row {
    id: tray

    signal menuRequested(var item, real center)

    spacing: 8
    visible: icons.count > 0

    Repeater {
        id: icons
        model: SystemTray.items

        Rectangle {
            id: icon

            required property var modelData

            function openMenu(): void {
                tray.menuRequested(modelData, icon.mapToItem(null, width / 2, 0).x);
            }

            anchors.verticalCenter: parent.verticalCenter
            width: 24
            height: 24
            radius: 6
            color: hover.hovered ? Colors.bgHighlight : "transparent"

            Accessible.role: Accessible.Button
            Accessible.name: modelData.tooltipTitle || modelData.title || modelData.id

            Image {
                anchors.centerIn: parent
                width: 18
                height: 18
                sourceSize: Qt.size(36, 36)
                source: icon.modelData.icon
            }

            HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                onTapped: icon.modelData.onlyMenu ? icon.openMenu() : icon.modelData.activate()
            }
            TapHandler {
                acceptedButtons: Qt.MiddleButton
                onTapped: icon.modelData.secondaryActivate()
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: if (icon.modelData.hasMenu) icon.openMenu()
            }
            WheelHandler {
                onWheel: event => icon.modelData.scroll(event.angleDelta.y, false)
            }
        }
    }
}
