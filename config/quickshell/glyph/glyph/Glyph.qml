import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs
import qs.components

// Glyph: screen edges like LEDs on back, instead of OSD and popups in middle of screen.
// Top — flash on notification (critical red) and "island" with it, right — volume/brightness bottom to top,
// bottom — progress of long tasks (notifications with hint value) or focus timer (Focus). Fade in 3 s
Scope {
    id: root

    // flash and island — under bar if top and exists on focused screen (there they stand)
    readonly property var monitor: Hyprland.focusedMonitor
    readonly property var noteScreen: Quickshell.screens.find(s => s.name === monitor?.name) ?? null
    readonly property bool underBar: Theme.state.barAt === "top" && Theme.scr(monitor?.name, "bar")
    readonly property bool popupsAllowed: {
        if (Theme.state.notifyFullscreen) return true;
        const active = monitor?.activeWorkspace;
        const focused = Hyprland.activeToplevel?.workspace;
        return !fullscreen(active) && !(focused !== active && focused?.monitor === monitor && fullscreen(focused));
    }
    function fullscreen(workspace) {
        return workspace?.toplevels.values.some(t => t.wayland?.fullscreen) ?? false;
    }
    onPopupsAllowedChanged: {
        if (popupsAllowed) return;
        note = null;
        noteT.stop();
        stack.clear();
        refs = {};
    }

    // ---- right: volume and brightness ----
    property string kind: "vol"
    property real value: 0
    property bool armed: false // don't show first values at start
    Timer { running: true; interval: 1500; onTriggered: root.armed = true }
    function level(k, v) {
        if (!armed || !Theme.state.edges) return;
        kind = k;
        value = v;
        side.shown = true;
        sideT.restart();
    }
    Connections {
        target: Sys.sink?.audio ?? null
        function onVolumeChanged() { root.level("vol", Sys.muted ? 0 : Sys.vol); }
        function onMutedChanged() { root.level("vol", Sys.muted ? 0 : Sys.vol); }
    }
    Connections {
        target: Sys
        function onBriChanged() { root.level("bri", Sys.bri); }
    }
    Timer { id: sideT; interval: 3000; onTriggered: side.shown = false }

    // ---- top: new notification — bar flash and tile into island stack ----
    property var note: null // last, for flash
    // stack: field snapshots (notification may close while tile leaves — object gone), object itself — in refs for action
    ListModel { id: stack }
    property var refs: ({})
    property int seq: 0
    readonly property int most: 4
    // tile into stack: c — { app, summary, body, icon (icon theme), glyph (nerd font), crit }; ref — notification, for action
    function push(c, ref) {
        if (!popupsAllowed) return;
        root.note = { urgency: c.crit ? NotificationUrgency.Critical : NotificationUrgency.Normal };
        noteT.restart();
        const key = String(++root.seq);
        if (ref) root.refs[key] = ref;
        stack.insert(0, Object.assign({ key, app: "", summary: "", body: "", icon: "", glyph: "", crit: false, leaving: false }, c));
        // more than most — oldest of living leaves
        let live = 0;
        for (let i = 0; i < stack.count; i++) if (!stack.get(i).leaving && ++live > root.most) stack.setProperty(i, "leaving", true);
    }
    Connections {
        target: Notes
        function onArrived(n) {
            root.push({ app: n.appName || "app", summary: n.summary ?? "", body: n.body ?? "", icon: n.appIcon ?? "",
                        crit: n.urgency === NotificationUrgency.Critical }, n);
        }
    }

    // Keyboard state read from Hyprland, same as for the layout indicator in the bar.
    property string previousLayout: Sys.kbd
    Connections {
        target: Sys
        function onKbdChanged() {
            const previous = root.previousLayout;
            root.previousLayout = Sys.kbd;
            if (previous && Sys.kbd && Theme.state.notifyLayout) root.keyboardNotice("Keyboard layout", Sys.kbd);
        }
        function onKeyboardLockChanged(key, enabled) {
            if (key === "Caps Lock" ? Theme.state.notifyCapsLock : Theme.state.notifyNumLock)
                root.keyboardNotice(key, enabled ? "On" : "Off");
        }
    }
    function keyboardNotice(summary, body) {
        if (armed && !Theme.state.dnd) push({ app: "keyboard", summary, body, glyph: "\u{F030C}" });
    }

    // ---- power: charge plugged/unplugged, full, draining (15% — warn, 5% — red). Tile into island,
    // bypassing notification history. armed — not at start ----
    readonly property var bat: UPower.displayDevice
    readonly property int pct: Math.round((bat?.percentage ?? 0) * 100)
    property int warned: 100
    function hm(s) { const m = Math.round(s / 60); return m >= 60 ? `${Math.floor(m / 60)} h ${m % 60} m` : `${m} m`; }
    function power(summary, glyph, time, warning = false, crit = false) {
        const enabled = warning ? (Theme.state.notifyLowBattery ?? Theme.state.notifyPower) : Theme.state.notifyPower;
        if (root.armed && enabled && root.bat?.isLaptopBattery) root.push({ app: "power", summary, body: `${root.pct}%` + (time ? ` · ${time}` : ""), glyph, crit });
    }
    Connections {
        target: UPower
        function onOnBatteryChanged() {
            root.warned = 100;
            if (UPower.onBattery) root.power("On battery", "\u{F0079}", root.bat.timeToEmpty ? `${root.hm(root.bat.timeToEmpty)} left` : "");
            else root.power("Charging", "\u{F0084}", root.bat.timeToFull ? `full in ${root.hm(root.bat.timeToFull)}` : "");
        }
    }
    Connections {
        target: root.bat
        function onStateChanged() { if (root.bat.state === UPowerDeviceState.FullyCharged && !UPower.onBattery) root.power("Fully charged", "\u{F0079}"); }
        function onPercentageChanged() {
            if (!UPower.onBattery) return;
            if (root.pct <= 5 && root.warned > 5) { root.warned = 5; root.power("Battery critical", "\u{F0083}", "plug in now", true, true); }
            else if (root.pct <= 15 && root.warned > 15) { root.warned = 15; root.power("Battery low", "\u{F0083}", "plug in soon", true); }
        }
    }
    function dismiss(key) { for (let i = 0; i < stack.count; i++) if (stack.get(i).key === key) return stack.setProperty(i, "leaving", true); }
    function forget(key) {
        delete refs[key];
        for (let i = 0; i < stack.count; i++) if (stack.get(i).key === key) return stack.remove(i);
    }
    Timer { id: noteT; interval: 3000; onTriggered: root.note = null }
    readonly property bool crit: note?.urgency === NotificationUrgency.Critical

    Edge {
        id: top
        shown: root.popupsAllowed && !!root.note && Theme.state.edges
        screen: root.noteScreen
        anchors.top: true
        margins.top: root.underBar ? Math.ceil(78 * Theme.s) : 0
        implicitWidth: Math.ceil(640 * Theme.s)
        implicitHeight: Math.ceil(30 * Theme.s)
        Seg {
            x: 20
            y: 4
            width: 600
            height: 4
            n: 12
            f: 1
            on: root.crit ? Theme.red : Theme.fg
            layer.enabled: true
            layer.effect: Glow {}
            SequentialAnimation on opacity {
                running: top.shown
                loops: Animation.Infinite
                NumberAnimation { from: 0.15; to: 1; duration: 720; easing.type: Easing.InOutSine }
                NumberAnimation { from: 1; to: 0.15; duration: 1680; easing.type: Easing.InOutSine }
            }
        }
    }

    // island: stack of tiles top center, new on top. White outline (critical — red), icon in circle, red dot.
    // Each — like dynamic island: falls as pill, spreads into tile, text appears last; leaves back, and its place
    // collapses — lower ones pull up. Own life for each 4 s, hover on stack holds all.
    // Fixed-size window (under most tiles), mouse caught only by the stack itself
    PanelWindow {
        id: islWin
        visible: root.popupsAllowed && stack.count > 0
        screen: root.noteScreen
        anchors.top: true
        margins.top: root.underBar ? Math.ceil(78 * Theme.s) : 0
        implicitWidth: Math.ceil(600 * Theme.s)
        implicitHeight: Math.ceil((24 + root.most * 132) * Theme.s)
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region { item: col }
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "glyph-island"

        readonly property real screenW: (screen?.width ?? Quickshell.screens[0]?.width ?? 1920) / Theme.s
        readonly property real screenH: (screen?.height ?? Quickshell.screens[0]?.height ?? 1080) / Theme.s
        GlassWall {
            id: islGlass
            active: Theme.isGlass("island") && islWin.visible
            screenName: islWin.screen?.name ?? ""
            screenW: islWin.screenW
            screenH: islWin.screenH
        }

        Stage {
            Column {
                id: col
                y: 24
                width: 600
                HoverHandler { id: hov }

                Repeater {
                    model: stack

                    Item {
                        id: c
                        required property int index
                        required property string key
                        required property string app
                        required property string summary
                        required property string body
                        required property string icon
                        required property string glyph
                        required property bool crit
                        required property bool leaving

                        // p 0…1 linear, each phase its own ease-out-quart (like glide)
                        property real p: 0
                        Component.onCompleted: p = Qt.binding(() => leaving ? 0 : 1)
                        Behavior on p { NumberAnimation { duration: c.leaving ? 450 : 700 } }
                        onPChanged: if (leaving && p <= 0) Qt.callLater(root.forget, key)
                        function ph(a, b) { const x = Math.max(0, Math.min(1, (p - a) / (b - a))); return 1 - Math.pow(1 - x, 4); }
                        readonly property real drop: ph(0, 0.3)   // pill drops
                        readonly property real grow: ph(0.25, 0.8) // and spreads into tile
                        readonly property real full: Math.max(86, txt.height + 32)

                        width: 600
                        height: (40 + (full - 40) * grow + 12) * drop // stack place grows and collapses with tile
                        Timer { running: !c.leaving && !hov.hovered; interval: 4000; onTriggered: root.dismiss(c.key) }

                        Rectangle {
                            id: pillBox
                            width: 140 + (600 - 140) * c.grow
                            height: 40 + (c.full - 40) * c.grow
                            x: (600 - width) / 2
                            y: -24 * (1 - c.drop)
                            opacity: c.drop
                            radius: Theme.corner(Math.min(34, height / 2))
                            clip: true
                            color: islGlass.ready ? "transparent" : Theme.surf("island", false)
                            border { width: islGlass.ready ? 0 : 1; color: c.crit ? Theme.red : Theme.isGlass("island") ? Theme.fade(Theme.fg, Theme.light ? 0.35 : 0.45) : Theme.fg }
                            Glass {
                                wall: islGlass
                                part: "island"
                                rad: pillBox.radius
                                rim: c.crit ? Theme.red : Theme.fade(Theme.fg, Theme.light ? 0.35 : 0.45)
                                rx: (islWin.screenW - 600) / 2 + pillBox.x
                                ry: (root.underBar ? 78 : 0) + col.y + c.y + pillBox.y
                                sw: islWin.screenW
                                sh: islWin.screenH
                            }

                            // content — full size centered: text width doesn't change while tile grows
                            Item {
                                anchors.centerIn: parent
                                width: 600
                                height: c.full
                                opacity: c.ph(0.7, 1)

                                Rectangle {
                                    id: ic
                                    x: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 54
                                    height: 54
                                    radius: 27
                                    color: Theme.tile("island")
                                    Icon { anchors.centerIn: parent; visible: !img.visible; text: c.glyph || "\u{F009A}"; font.pixelSize: 24 }
                                    Image {
                                        id: img
                                        anchors.centerIn: parent
                                        width: 28
                                        height: 28
                                        visible: status === Image.Ready
                                        source: c.icon ? Quickshell.iconPath(c.icon, true) : ""
                                        sourceSize: Qt.size(28, 28)
                                        layer.enabled: true
                                        layer.effect: Dm { step: 2 }
                                    }
                                }
                                Column {
                                    id: txt
                                    anchors { left: ic.right; leftMargin: 16; right: dot.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
                                    Lb { width: parent.width; elide: Text.ElideRight; text: `${c.app} · now` }
                                    Text {
                                        width: parent.width
                                        topPadding: 2
                                        elide: Text.ElideRight
                                        text: c.summary
                                        textFormat: Text.PlainText
                                        font { family: Theme.ui; pixelSize: 17; weight: Font.DemiBold }
                                        color: Theme.fg
                                    }
                                    Text {
                                        width: parent.width
                                        visible: !!c.body
                                        elide: Text.ElideRight
                                        maximumLineCount: 2
                                        wrapMode: Text.Wrap
                                        textFormat: Text.PlainText
                                        text: c.body
                                        font { family: Theme.ui; pixelSize: 14 }
                                        color: Theme.grey
                                    }
                                }
                                // red dot — only on newest: one red on screen
                                Rectangle { id: dot; visible: c.index === 0; anchors { right: parent.right; rightMargin: 22; verticalCenter: parent.verticalCenter } width: 12; height: 12; radius: 6; color: Theme.accent }
                            }

                            // click — default action; tile leaves, stays in history. Notification may already close —
                            // from object remains empty wrapper without actions
                            TapHandler {
                                onTapped: {
                                    root.refs[c.key]?.actions?.find(a => a.identifier === "default")?.invoke();
                                    root.dismiss(c.key);
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- right ----
    Edge {
        id: side
        anchors.right: true
        implicitWidth: Math.ceil(160 * Theme.s)
        implicitHeight: Math.ceil(520 * Theme.s)
        Lit {
            x: 160 - 5 - 5
            y: 10
            width: 5
            height: 500
            n: 20
            vertical: true
            f: root.value
        }
        Tag {
            vertical: true // for vertical bar and capsule stands: icon above number
            anchors { right: parent.right; rightMargin: 26; verticalCenter: parent.verticalCenter }
            Icon { text: root.kind === "bri" ? "\u{F00E0}" : Sys.muted ? "\u{F075F}" : "\u{F057E}" }
            Num { text: Math.round(root.value * 100); font.pixelSize: 30 }
        }
    }

    // ---- bottom: task progress, without it — running focus timer (one bar, without capsule: hangs tens of minutes) ----
    readonly property var task: popupsAllowed ? Notes.task : null
    readonly property real progress: task ? Math.max(0, Math.min(100, task.hints.value ?? 0)) / 100 : Focus.f
    Connections {
        target: Focus
        function onDone() { root.push({ app: "focus", summary: "Focus done", body: `${Focus.minutes} min`, glyph: "\u{F13AB}" }); }
    }
    Edge {
        shown: (!!root.task || Focus.running) && Theme.state.edges
        screen: root.noteScreen
        anchors.bottom: true
        implicitWidth: Math.ceil(1100 * Theme.s)
        implicitHeight: Math.ceil(110 * Theme.s)
        Lit {
            x: 10
            y: 110 - 5 - 5
            width: 1080
            height: 5
            n: 40
            f: root.progress
        }
        Tag {
            visible: !!root.task
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 26 }
            Icon { text: "\u{F01DA}" }
            Lb { text: root.task?.summary ?? ""; color: Theme.fg }
            Num { text: Math.round(root.progress * 100) + "%"; font.pixelSize: 26 }
        }
    }

    // bar at edge: mouse-passthrough, drawn in layout pixels
    component Edge: PanelWindow {
        property bool shown
        default property alias content: st.data
        visible: shown
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        mask: Region {}
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "glyph-edge"
        Stage { id: st }
    }
    // capsule-value next to bar; vertical — content column
    component Tag: Rectangle {
        default property alias content: box.data
        property bool vertical
        width: vertical ? Math.max(52, box.width + 24) : box.width + 32
        height: vertical ? box.height + 36 : 52
        radius: Theme.corner(Math.min(width, height) / 2)
        color: Theme.surf("island", false)
        border { width: 1; color: Theme.rim("island") }
        Grid {
            id: box
            anchors.centerIn: parent
            columns: parent.vertical ? 1 : 99
            spacing: parent.vertical ? 10 : 12
            horizontalItemAlignment: Grid.AlignHCenter
            verticalItemAlignment: Grid.AlignVCenter
        }
    }
    // glowing lit segments — only "shadow" in whole shell
    component Glow: MultiEffect {
        shadowEnabled: true
        shadowColor: Theme.glow
        shadowBlur: 0.7
        blurMax: 20
        shadowHorizontalOffset: 0
        shadowVerticalOffset: 0
    }
}
