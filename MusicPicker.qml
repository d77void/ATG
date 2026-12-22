// Artist and album picker adapted from Utumno (MIT, Copyright 2026 Daniel Azevedo).
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "theme"

MenuWindow {
    id: picker

    required property CmusControl cmus

    property var targetScreen: Qt.application.screens[0]
    property string musicDir: ""
    property bool musicDirResolved: false
    property var pendingScreen: null
    property bool pendingOpen: false

    property var albums: []
    property var seenAlbums: ({})
    property bool loading: false
    property string query: ""
    property int selected: 0

    readonly property string font: "JetBrainsMono Nerd Font"
    readonly property int fsize: 13
    readonly property var results: {
        picker.albums;
        const needle = query.trim().toLowerCase();
        if (!needle)
            return picker.albums;
        return picker.albums.filter(album => album.display.toLowerCase().includes(needle));
    }

    screen: targetScreen
    x: targetScreen.virtualX + Math.round((targetScreen.width - width) / 2)
    y: targetScreen.virtualY + Math.round((targetScreen.height - height) / 2)
    width: Math.min(560, targetScreen.width - 20)
    height: Math.min(420, targetScreen.height - 20)
    title: "ATG Music"

    Component.onCompleted: musicDirProc.running = true

    onResultsChanged: selected = 0

    Process {
        id: musicDirProc
        command: ["sh", "-c", `
            if [ -n "$ATG_MUSIC_DIR" ]; then
                printf '%s' "$ATG_MUSIC_DIR"
                exit 0
            fi
            d=""
            command -v xdg-user-dir >/dev/null 2>&1 && d=$(xdg-user-dir MUSIC 2>/dev/null)
            [ -z "$d" ] || [ "$d" = "$HOME" ] && d="$HOME/Música"
            printf '%s' "$d"
        `]
        stdout: StdioCollector {
            onStreamFinished: {
                picker.musicDir = text || (Quickshell.env("HOME") + "/Música");
                picker.musicDirResolved = true;
                if (picker.pendingOpen) {
                    const out = picker.pendingScreen;
                    picker.pendingOpen = false;
                    picker.pendingScreen = null;
                    picker.doOpen(out);
                }
            }
        }
    }

    function open(output: var): void {
        if (visible)
            return;
        if (!musicDirResolved) {
            pendingScreen = output ?? Qt.application.screens[0];
            pendingOpen = true;
            return;
        }
        doOpen(output ?? Qt.application.screens[0]);
    }

    function doOpen(output: var): void {
        if (output)
            targetScreen = output;
        searchField.clear();
        query = "";
        selected = 0;
        reload();
        showMenu();
        raise();
        searchField.forceActiveFocus();
    }

    function toggle(output: var): void {
        if (visible)
            hide();
        else
            open(output);
    }

    function reload(): void {
        loading = true;
        albums = [];
        seenAlbums = ({});
        scanProc.command = ["sh", "-c", `
            mdir="$1"
            have_ffprobe=0
            command -v ffprobe >/dev/null 2>&1 && have_ffprobe=1
            dirs=$({
                cmus-remote -C 'save -l -' 2>/dev/null | sed 's#/[^/]*$##'
                find "$mdir" -type f \( -iname '*.mp3' -o -iname '*.flac' -o -iname '*.ogg' -o -iname '*.opus' -o -iname '*.m4a' -o -iname '*.wav' -o -iname '*.wma' \) 2>/dev/null | sed 's#/[^/]*$##'
            } | sort -u)
            printf '%s\n' "$dirs" | while IFS= read -r dir; do
                [ -z "$dir" ] && continue
                artist=""
                album=""
                if [ "$have_ffprobe" = 1 ]; then
                    file=$(find "$dir" -maxdepth 1 -type f \( -iname '*.mp3' -o -iname '*.flac' -o -iname '*.ogg' -o -iname '*.opus' -o -iname '*.m4a' -o -iname '*.wav' -o -iname '*.wma' \) 2>/dev/null | sort | head -n1)
                    if [ -n "$file" ]; then
                        tags=$(ffprobe -v error -show_entries format_tags=album_artist,artist,album -of default=noprint_wrappers=1:nokey=0 "$file" 2>/dev/null)
                        artist=$(printf '%s\n' "$tags" | grep -i '^TAG:album_artist=' | head -n1 | cut -d= -f2-)
                        [ -z "$artist" ] && artist=$(printf '%s\n' "$tags" | grep -i '^TAG:artist=' | head -n1 | cut -d= -f2-)
                        album=$(printf '%s\n' "$tags" | grep -i '^TAG:album=' | head -n1 | cut -d= -f2-)
                    fi
                fi
                printf '%s\t%s\t%s\n' "$dir" "$artist" "$album"
            done
        `, "sh", musicDir];
        scanProc.running = true;
    }

    function moveSelection(delta: int): void {
        if (results.length)
            selected = (selected + delta + results.length) % results.length;
        else
            selected = 0;
    }

    function playSelected(): void {
        if (results.length)
            play(results[selected]);
    }

    function play(album: var): void {
        if (!album)
            return;
        hide();
        cmus.playAlbum(album.path);
    }

    function playPath(path: string): void {
        cmus.playAlbum(path);
    }

    Process {
        id: scanProc
        environment: picker.cmus.cmusEnv
        stdout: SplitParser {
            onRead: line => {
                if (!line.trim())
                    return;
                const parts = line.split("\t");
                if (parts.length < 3)
                    return;
                const path = parts[0];
                const tagArtist = parts[1].trim();
                const tagAlbum = parts[2].trim();

                const segs = path.split("/");
                const dirAlbum = segs[segs.length - 1];
                const dirArtist = segs.length > 1 ? segs[segs.length - 2] : "";

                const artist = tagArtist || dirArtist || "Unknown Artist";
                const album = tagAlbum || dirAlbum;
                const display = artist + " — " + album;

                const key = display.toLowerCase();
                if (picker.seenAlbums[key])
                    return;
                picker.seenAlbums[key] = true;

                const next = picker.albums.slice();
                next.push({ artist: artist, album: album, path: path, display: display });
                picker.albums = next;
            }
        }
        onExited: picker.loading = false
    }

    IpcHandler {
        target: "musicpicker"
        function toggle(): void { picker.toggle(Qt.application.screens[0]); }
        function open(): void { picker.open(Qt.application.screens[0]); }
        function close(): void { picker.hide(); }
        function reload(): void { picker.reload(); }
        function play(path: string): void { picker.playPath(path); }
    }

    Rectangle {
        anchors.fill: parent
        radius: Colors.windowRadius
        color: Colors.bg
        border.color: Colors.magenta
        border.width: 2

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 14
            spacing: 10

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 44
                radius: 8
                color: Colors.bgDark
                border.color: searchField.activeFocus ? Colors.magenta : Colors.muted

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    spacing: 8

                    Text {
                        text: "󰎈"
                        textFormat: Text.PlainText
                        font.family: picker.font
                        font.pixelSize: picker.fsize + 2
                        color: Colors.magenta
                    }

                    TextInput {
                        id: searchField

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        color: Colors.fg
                        selectionColor: Colors.magenta
                        selectedTextColor: Colors.bg
                        font.family: picker.font
                        font.pixelSize: picker.fsize + 1
                        selectByMouse: true
                        focus: true

                        onTextChanged: picker.query = text

                        Keys.onEscapePressed: picker.hide()
                        Keys.onUpPressed: picker.moveSelection(-1)
                        Keys.onDownPressed: picker.moveSelection(1)
                        Keys.onTabPressed: picker.moveSelection(1)
                        Keys.onReturnPressed: picker.playSelected()
                        Keys.onEnterPressed: picker.playSelected()

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !searchField.text
                            text: "Search Artist / Album…"
                            color: Colors.fgDark
                            font: searchField.font
                        }
                    }
                }
            }

            ListView {
                id: list

                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: 2
                model: picker.visible ? picker.results : []
                currentIndex: picker.selected
                boundsBehavior: Flickable.StopAtBounds

                onCurrentIndexChanged: {
                    if (currentIndex >= 0)
                        positionViewAtIndex(currentIndex, ListView.Contain);
                }

                delegate: Rectangle {
                    required property int index
                    required property var modelData

                    width: list.width
                    height: 48
                    radius: 8
                    color: index === picker.selected
                        ? Colors.blend(Colors.bg, Colors.magenta, 0.22)
                        : rowHover.hovered ? Colors.bgHighlight : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 12

                        Rectangle {
                            width: 3
                            height: 26
                            radius: 2
                            color: index === picker.selected ? Colors.magenta : "transparent"
                        }

                        Text {
                            text: "󰎈"
                            textFormat: Text.PlainText
                            font.family: picker.font
                            font.pixelSize: picker.fsize + 4
                            color: Colors.muted
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Text {
                                Layout.fillWidth: true
                                text: modelData.album
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.family: picker.font
                                font.pixelSize: picker.fsize + 1
                                font.bold: index === picker.selected
                                color: Colors.fg
                            }

                            Text {
                                Layout.fillWidth: true
                                text: modelData.artist
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                font.family: picker.font
                                font.pixelSize: picker.fsize - 2
                                color: Colors.fgDark
                            }
                        }
                    }

                    HoverHandler {
                        id: rowHover
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: if (hovered) picker.selected = index
                    }
                    TapHandler { onTapped: picker.play(modelData) }
                }

                Text {
                    anchors.centerIn: parent
                    visible: picker.results.length === 0
                    text: picker.loading
                        ? "Loading albums…"
                        : "No albums found in cmus's library\nor in " + picker.musicDir
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    font.family: picker.font
                    font.pixelSize: picker.fsize
                    color: Colors.fgDark
                }
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                text: picker.results.length + " / " + picker.albums.length + " albums"
                textFormat: Text.PlainText
                font.family: picker.font
                font.pixelSize: picker.fsize - 2
                color: Colors.muted
            }
        }
    }
}
