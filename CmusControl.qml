// cmus transport and status service adapted from Utumno (MIT, Copyright 2026 Daniel Azevedo).
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root

    property bool running: false
    property string status: "stopped"
    property string track: "—"

    // A tmux/screen-hosted cmus can outlive a session restart, so read its
    // XDG_RUNTIME_DIR and HOME from /proc/<pid>/environ when available.
    property string cmusRuntimeDir: ""
    property string cmusHome: ""
    property bool retryAfterEnv: false
    readonly property var cmusEnv: cmusRuntimeDir
        ? ({ XDG_RUNTIME_DIR: cmusRuntimeDir, HOME: cmusHome || Quickshell.env("HOME") })
        : ({})

    property string albumSkipTarget: ""
    property int albumSkipDirection: 1
    property int albumSkipStepsLeft: 0

    property string pendingAlbumPath: ""
    property int albumPlayAttempts: 0

    Component.onCompleted: discoverEnv(true)

    function discoverEnv(queryAfter: bool): void {
        retryAfterEnv = queryAfter;
        if (!envDiscoverProc.running)
            envDiscoverProc.running = true;
    }

    function parseQuery(text: string): var {
        let state = "stopped", artist = "", title = "", album = "";
        for (const line of text.split("\n")) {
            if (line.startsWith("status "))
                state = line.slice(7).trim();
            else if (line.startsWith("tag artist "))
                artist = line.slice(11).trim();
            else if (line.startsWith("tag title "))
                title = line.slice(10).trim();
            else if (line.startsWith("tag album "))
                album = line.slice(10).trim();
        }
        return { status: state, artist: artist, title: title, album: album };
    }

    function refresh(): void {
        if (queryProc.running || envDiscoverProc.running)
            return;
        if (!cmusRuntimeDir)
            discoverEnv(true);
        else
            queryProc.running = true;
    }

    function prev(): void {
        if (!prevProc.running)
            prevProc.running = true;
    }

    function togglePlay(): void {
        if (!toggleProc.running)
            toggleProc.running = true;
    }

    function next(): void {
        if (!nextProc.running)
            nextProc.running = true;
    }

    function startHeadless(): void {
        if (startProc.running)
            return;
        startProc.command = ["sh", "-c", `
            tmux kill-session -t cmus >/dev/null 2>&1
            if command -v tmux >/dev/null 2>&1; then
                tmux new-session -d -s cmus "XDG_RUNTIME_DIR=\"$1\" HOME=\"$2\" exec cmus"
                exit 0
            fi
            if command -v screen >/dev/null 2>&1; then
                screen -dmS cmus sh -c 'XDG_RUNTIME_DIR="$1" HOME="$2" exec cmus' sh "$1" "$2"
                exit 0
            fi
            exit 1
        `, "sh", Quickshell.env("XDG_RUNTIME_DIR") || "", Quickshell.env("HOME") || ""];
        startProc.running = true;
    }

    function skipAlbum(direction: int): void {
        if (albumStartQuery.running || albumStep.running || albumCheckQuery.running)
            return;
        albumSkipDirection = direction;
        albumSkipStepsLeft = 300;
        albumStartQuery.running = true;
    }

    function playAlbum(path: string): void {
        pendingAlbumPath = path;
        albumPlayAttempts = 0;
        if (!albumPlayProbe.running)
            albumPlayProbe.running = true;
    }

    function queueAndPlay(path: string): void {
        qAddProc.command = ["cmus-remote", "-q", path];
        qClearProc.running = true;
    }

    Process {
        id: envDiscoverProc
        command: ["sh", "-c",
            "pid=$(pgrep -x cmus 2>/dev/null | head -n1); " +
            "[ -z \"$pid\" ] && pid=$(ps -eo pid,comm 2>/dev/null | awk '$2==\"cmus\"{print $1; exit}'); " +
            "[ -n \"$pid\" ] && tr '\\0' '\\n' < /proc/$pid/environ 2>/dev/null | grep -E '^(XDG_RUNTIME_DIR|HOME)=' || true"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                let runtimeDir = "", homeDir = "";
                for (const line of text.split("\n")) {
                    if (line.startsWith("XDG_RUNTIME_DIR="))
                        runtimeDir = line.slice("XDG_RUNTIME_DIR=".length);
                    else if (line.startsWith("HOME="))
                        homeDir = line.slice("HOME=".length);
                }
                root.cmusRuntimeDir = runtimeDir;
                root.cmusHome = homeDir;
            }
        }
        onExited: {
            if (root.retryAfterEnv) {
                root.retryAfterEnv = false;
                queryProc.running = true;
            }
        }
    }

    Process {
        id: queryProc
        command: ["cmus-remote", "-Q"]
        environment: root.cmusEnv
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() === "") {
                    root.running = false;
                    root.status = "stopped";
                    root.track = "—";
                    return;
                }
                const q = root.parseQuery(text);
                let label = (q.artist && q.title) ? (q.artist + " — " + q.title) : (q.title || "—");
                if (label.length > 42)
                    label = label.slice(0, 40) + "…";
                root.running = true;
                root.status = q.status;
                root.track = label;
            }
        }
        onExited: code => {
            if (code !== 0) {
                const hadCachedEnv = root.cmusRuntimeDir !== "";
                root.running = false;
                root.status = "stopped";
                root.track = "—";
                root.cmusRuntimeDir = "";
                root.cmusHome = "";
                if (hadCachedEnv)
                    root.discoverEnv(true);
            }
        }
    }

    Process { id: prevProc; command: ["cmus-remote", "-r"]; environment: root.cmusEnv; onExited: root.refresh() }
    Process { id: toggleProc; command: ["cmus-remote", "-u"]; environment: root.cmusEnv; onExited: root.refresh() }
    Process { id: nextProc; command: ["cmus-remote", "-n"]; environment: root.cmusEnv; onExited: root.refresh() }

    Process {
        id: startProc
        onExited: startRestartTimer.restart()
    }

    Timer {
        id: startRestartTimer
        interval: 1200
        onTriggered: root.discoverEnv(true)
    }

    Process {
        id: albumStartQuery
        command: ["cmus-remote", "-Q"]
        environment: root.cmusEnv
        stdout: StdioCollector {
            onStreamFinished: {
                const q = root.parseQuery(text);
                if (q.status === "stopped")
                    return;
                root.albumSkipTarget = q.album;
                albumStep.command = ["cmus-remote", root.albumSkipDirection > 0 ? "-n" : "-r"];
                albumStep.running = true;
            }
        }
    }

    Process {
        id: albumStep
        environment: root.cmusEnv
        onExited: albumCheckQuery.running = true
    }

    Process {
        id: albumCheckQuery
        command: ["cmus-remote", "-Q"]
        environment: root.cmusEnv
        stdout: StdioCollector {
            onStreamFinished: {
                const q = root.parseQuery(text);
                if (q.status === "stopped" || root.albumSkipTarget === "" ||
                    q.album !== root.albumSkipTarget || root.albumSkipStepsLeft <= 0) {
                    root.refresh();
                    return;
                }
                root.albumSkipStepsLeft--;
                albumStep.running = true;
            }
        }
    }

    Process {
        id: albumPlayProbe
        command: ["cmus-remote", "-Q"]
        environment: root.cmusEnv
        onExited: code => {
            if (code === 0) {
                root.queueAndPlay(root.pendingAlbumPath);
                return;
            }
            if (root.albumPlayAttempts === 0)
                root.startHeadless();
            root.albumPlayAttempts++;
            if (root.albumPlayAttempts < 20)
                albumPlayRetryTimer.restart();
        }
    }

    Timer {
        id: albumPlayRetryTimer
        interval: 250
        onTriggered: root.discoverEnv(false)
    }

    Connections {
        target: envDiscoverProc
        function onExited(): void {
            if (root.albumPlayAttempts > 0 && root.albumPlayAttempts < 20 && !albumPlayProbe.running)
                albumPlayProbe.running = true;
        }
    }

    Process { id: qClearProc; command: ["cmus-remote", "-q", "-c"]; environment: root.cmusEnv; onExited: qAddProc.running = true }
    Process { id: qAddProc; environment: root.cmusEnv; onExited: qNextProc.running = true }
    Process { id: qNextProc; command: ["cmus-remote", "-n"]; environment: root.cmusEnv; onExited: qPlayProc.running = true }
    Process { id: qPlayProc; command: ["cmus-remote", "-p"]; environment: root.cmusEnv; onExited: root.refresh() }
}
