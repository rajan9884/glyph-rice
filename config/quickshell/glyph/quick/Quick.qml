import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Networking
import Quickshell.Services.Notifications
import Quickshell.Wayland
import qs
import qs.components
import qs.settings
import qs.services

// quick settings: Super+A or tray click. Panel 470 at right edge, pressed to bottom, slides from right: clock, Wi-Fi/Bluetooth pills,
// round tiles, sliders (filled — white pill, empty — dots), mini-player, notifications. Windows behind dim 35%
PanelWindow {
    id: root

    signal powerRequested
    signal settingsRequested
    signal portalRequested

    property bool open: false
    // peeked — opened by hover on right edge (Hot): doesn't grab keyboard, cursor left panel — closes itself
    property bool peeked: false
    function toggle() { peeked = false; open = !open; }
    function close() { open = false; }
    // click inside — panel pinned: then closes as usual (esc, outside), hover no longer decides
    function pin() { peeked = false; }
    function peek() {
        if (open) return;
        peeked = true;
        open = true;
    }
    // open list: "wifi" | "bt" — under pills (Picker), "rec" — under tiles (Rec), "" — nothing
    property string pick: ""
    property int noteSel: -1
    readonly property var noteModel: Notes.list.slice().reverse()
    onOpenChanged: {
        if (open) {
            Sys.earRun([]);
            noteSel = noteModel.length > 0 ? 0 : -1;
            panel.forceActiveFocus();
        } else {
            pick = "";
            noteSel = -1;
        }
    }
    onVisibleChanged: if (visible && open) panel.forceActiveFocus()
    onNoteModelChanged: {
        const n = noteModel.length;
        if (n === 0) noteSel = -1;
        else if (open) noteSel = noteSel < 0 ? 0 : Math.min(noteSel, n - 1);
        Qt.callLater(ensureNoteVisible);
    }
    onNoteSelChanged: Qt.callLater(ensureNoteVisible)
    function ensureNoteVisible() {
        if (noteSel < 0 || noteSel >= notes.count) return;
        if (noteSel === 0) notes.positionViewAtBeginning();
        else if (noteSel === notes.count - 1) notes.positionViewAtEnd();
        else notes.positionViewAtIndex(noteSel, ListView.Contain);
    }
    function moveNote(delta) {
        const n = noteModel.length;
        if (!n) { noteSel = -1; return; }
        pin();
        noteSel = noteSel < 0 ? (delta >= 0 ? 0 : n - 1) : Math.max(0, Math.min(noteSel + delta, n - 1));
    }
    function jumpNote(idx) {
        const n = noteModel.length;
        if (!n) { noteSel = -1; return; }
        pin();
        noteSel = Math.max(0, Math.min(idx, n - 1));
    }
    function activateNote(idx) {
        const it = noteModel[idx];
        if (!it) return;
        pin();
        const def = it.actions.find(a => a.identifier === "default");
        if (def) def.invoke();
        if (it.tracked) it.dismiss();
    }
    function dismissNote(idx) {
        const it = noteModel[idx];
        if (!it) return;
        pin();
        if (it.tracked) it.dismiss();
    }
    // cursor 500ms outside panel and Hot strip — close. seen: Hyprland doesn't give cursor of fresh surface until mouse moves —
    // before first movement unknown where it is, panel waits (otherwise with still cursor opened and immediately closed)
    Timer { interval: 500; running: root.open && root.peeked && seen.hovered && !keep.hovered && !edge.hovered; onTriggered: root.close() }

    property real t: open ? 1 : 0
    Behavior on t { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }

    visible: t > 0
    anchors { left: true; right: true; top: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "glyph-quick"

    readonly property var wifi: Networking.devices.values.find(d => d.type === DeviceType.Wifi) ?? null
    readonly property var net: wifi?.networks.values.find(n => n.connected) ?? null
    readonly property var bt: Bluetooth.defaultAdapter
    readonly property var btDev: Bluetooth.devices.values.find(d => d.connected) ?? null
    SystemClock { id: clock; precision: SystemClock.Minutes }

    Rectangle {
        anchors.fill: parent
        color: Theme.bg
        opacity: (Theme.isGlass("quick") ? 0.25 : 0.35) * root.t
        MouseArea { anchors.fill: parent; onClicked: root.close() }
    }

    GlassWall {
        id: quickGlass
        active: Theme.isGlass("quick") && root.visible
        screenName: root.screen?.name ?? ""
        screenW: stage.width
        screenH: stage.height
    }

    Stage {
        id: stage
        HoverHandler { id: seen }
        // hover zone: panel and strip to screen edge — cursor right at edge isn't "left", otherwise it would close
        // and immediately reopened. Panel inside zone, not neighbor: HoverHandler of buttons (mode cells, Picker rows) extinguishes
        // neighbor's hover under it, but not ancestor's
        Item {
            anchors { right: parent.right; bottom: parent.bottom }
            width: panel.width + panel.anchors.rightMargin
            height: panel.height + 14
            HoverHandler { id: keep }
            Rectangle {
                id: panel
                anchors { right: parent.right; rightMargin: 14 - 24 * (1 - root.t); bottom: parent.bottom; bottomMargin: 14 }
                width: 470
                height: col.height + 44
                opacity: root.t
                radius: Theme.corner(36)
                color: quickGlass.ready ? "transparent" : Theme.surf("quick", false)
                border { width: quickGlass.ready ? 0 : 1; color: Theme.rim("quick") }
                Glass {
                    wall: quickGlass
                    part: "quick"
                    rad: panel.radius
                    rx: stage.width - panel.width - panel.anchors.rightMargin
                    ry: stage.height - panel.height - 14
                    sw: stage.width
                    sh: stage.height
                }
                focus: true
                Keys.onPressed: e => {
                    const ctrl = e.modifiers & Qt.ControlModifier;
                    const shift = e.modifiers & Qt.ShiftModifier;
                    if (e.key === Qt.Key_Escape) {
                        if (picker.ask) picker.ask = null;
                        else root.close();
                        e.accepted = true;
                        return;
                    }
                    if (picker.ask) return;
                    if (e.key === Qt.Key_Down || e.key === Qt.Key_J) {
                        root.moveNote(1);
                    } else if (e.key === Qt.Key_Up || e.key === Qt.Key_K) {
                        root.moveNote(-1);
                    } else if (e.key === Qt.Key_PageDown || (ctrl && e.key === Qt.Key_D)) {
                        root.moveNote(4);
                    } else if (e.key === Qt.Key_PageUp || (ctrl && e.key === Qt.Key_U)) {
                        root.moveNote(-4);
                    } else if (e.key === Qt.Key_Home || (e.key === Qt.Key_G && !shift)) {
                        root.jumpNote(0);
                    } else if (e.key === Qt.Key_End || (e.key === Qt.Key_G && shift)) {
                        root.jumpNote(root.noteModel.length - 1);
                    } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) {
                        if (root.noteModel.length > 0) root.activateNote(root.noteSel >= 0 ? root.noteSel : 0);
                        else return;
                    } else if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace || e.key === Qt.Key_X) {
                        if (!root.noteModel.length) return;
                        if (shift || ctrl) { root.pin(); Notes.clear(); }
                        else root.dismissNote(root.noteSel >= 0 ? root.noteSel : 0);
                    } else if (shift && e.key === Qt.Key_C) {
                        if (!root.noteModel.length) return;
                        root.pin();
                        Notes.clear();
                    } else {
                        return;
                    }
                    e.accepted = true;
                }
                MouseArea { anchors.fill: parent } // click on panel doesn't close

                Column {
                    id: col
                    x: 22
                    y: 22
                    width: parent.width - 44
                    spacing: 16

                    Item {
                        width: parent.width
                        height: 54
                        Row {
                            x: 6
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 14
                            Num { anchors.verticalCenter: parent.verticalCenter; text: `${Theme.hh(clock.date)}:${Qt.formatTime(clock.date, "mm")}`; font.pixelSize: 44 }
                            Lb { anchors.verticalCenter: parent.verticalCenter; text: Qt.locale("en_US").toString(clock.date, "ddd d MMM") }
                        }
                        Row {
                            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            spacing: 14
                            Round { icon: "\u{F0493}"; onClicked: { root.close(); root.settingsRequested(); } } // settings; shells — in their SHELL
                            Round { icon: "\u{F0425}"; onClicked: { root.close(); root.powerRequested(); } }
                        }
                    }

                    Column {
                        id: nets
                        width: parent.width
                        Row {
                            id: pills
                            width: parent.width
                            spacing: 12
                            Pill {
                                on: Networking.wifiEnabled
                                icon: on ? "\u{F05A9}" : "\u{F05AA}"
                                name: "Wi-Fi"
                                sub: !on ? "off" : (Networking.connectivity === NetworkConnectivity.Portal ? "sign in · " : "") + (root.net?.name ?? "no network")
                                picked: root.pick === "wifi"
                                onClicked: Networking.wifiEnabled = !Networking.wifiEnabled
                                onMenu: root.pick = picked ? "" : "wifi"
                            }
                            Pill {
                                on: root.bt?.enabled ?? false
                                icon: on ? "\u{F00AF}" : "\u{F00B2}"
                                name: "Bluetooth"
                                sub: !on ? "off" : root.btDev?.name ?? "on"
                                picked: root.pick === "bt"
                                onClicked: if (root.bt) root.bt.enabled = !root.bt.enabled
                                onMenu: root.pick = picked ? "" : "bt"
                            }
                        }
                        // list slides out height like notifications. Offset above it — inside: Column would add its own jerk
                        Item {
                            width: parent.width
                            height: picker.open ? picker.height + 16 : 0
                            Behavior on height { enabled: Rules.moving; NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
                            visible: height > 0
                            clip: true
                            Picker {
                                id: picker
                                y: 16
                                width: parent.width
                                kind: root.pick
                                onTouched: root.pin()
                                onPortalRequested: root.portalRequested()
                                // ceiling — screen minus rest of panel (notifications compress to zero): six networks don't push header off screen
                                max: stage.height - 28 - 44 - 16 - pills.height
                                    - col.children.filter(c => c.visible && c !== nets && c !== notes).reduce((s, c) => s + c.height + col.spacing, 0)
                            }
                        }
                    }

                    // Nothing / CMF headphones (Sys.ear): name and charge, below them ANC — cells like power modes
                    Column {
                        visible: !!Sys.ear
                        width: parent.width
                        spacing: 10
                        Item {
                            width: parent.width
                            height: 20
                            Lb { x: 6; text: Sys.buds?.name ?? "" }
                            Lb {
                                anchors.right: parent.right
                                rightPadding: 6
                                text: Sys.earBat.map(k => `${k} ${Sys.ear[k]}`).join(" · ")
                                color: Theme.fg
                            }
                        }
                        Rectangle {
                            id: anc
                            visible: Sys.ear?.mode !== undefined && Sys.ancModes.length > 0
                            width: parent.width
                            height: 54
                            radius: Theme.corner(27)
                            color: Theme.tile("quick")
                            readonly property real cell: (width - 12) / Math.max(1, Sys.ancModes.length)
                            readonly property int at: Sys.ancModes.findIndex(m => m[0] === Sys.ear?.mode)
                            Rectangle {
                                visible: anc.at >= 0
                                x: 6 + anc.cell * anc.at
                                y: 6
                                width: anc.cell
                                height: parent.height - 12
                                radius: height / 2
                                color: Theme.fg
                                Behavior on x { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
                            }
                            Repeater {
                                model: Sys.ancModes
                                Item {
                                    id: am
                                    required property var modelData
                                    required property int index
                                    x: 6 + anc.cell * index
                                    width: anc.cell
                                    height: anc.height
                                    Lb { anchors.centerIn: parent; text: am.modelData[1]; color: anc.at === am.index ? Theme.ink : Theme.grey }
                                    TapHandler { onTapped: { root.pin(); Sys.setAnc(am.modelData[0]); } }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                }
                            }
                        }
                    }

                    Grid {
                        width: parent.width
                        columns: 4
                        rowSpacing: 14
                        Tile { icon: "\u{F009B}"; name: "dnd"; on: Theme.state.dnd; onClicked: Theme.state.dnd = !Theme.state.dnd }
                        Tile { icon: "\u{F0594}"; name: "night"; on: Sys.night; onClicked: Sys.toggleNight() }
                        Tile { icon: "\u{F001D}"; name: "airplane"; on: Sys.air; onClicked: Sys.toggleAir() }
                        Tile { icon: "\u{F0176}"; name: "caffeine"; on: Sys.caffeine; onClicked: Sys.caffeine = !Sys.caffeine }
                        Tile { icon: on ? "\u{F036C}" : "\u{F036D}"; name: "mic"; on: Sys.micOn; onClicked: Sys.toggleMic() }
                        Tile { icon: "\u{F044A}"; name: "record"; on: Sys.rec; picked: root.pick === "rec"; onClicked: { root.close(); Sys.toggleRec(); } onMenu: root.pick = picked ? "" : "rec" }
                        Tile {
                            icon: "\u{F0483}"
                            name: Sys.vpnBusy ? (Sys.vpnWant === 1 ? "starting" : "stopping") : Sys.warpConnecting ? "connecting" : "vpn"
                            on: Sys.vpn
                            onClicked: Sys.toggleVpn()
                        }
                        Tile { icon: "\u{F050E}"; name: "dark"; on: !Theme.light; onClicked: Theme.setLight(!Theme.light) }
                    }

                    Rec { width: parent.width; visible: root.pick === "rec"; onTouched: root.pin(); onStart: { root.close(); Sys.toggleRec(); } }

                    Slider { icon: "\u{F00E0}"; visible: Sys.hasBri; value: Sys.bri; onMoved: v => Sys.setBri(v) }
                    Slider { icon: Sys.muted ? "\u{F075F}" : "\u{F057E}"; value: Sys.muted ? 0 : Sys.vol; onMoved: v => Sys.setVol(v) }

                    // power mode, like caelestia: four cells, white fill moves to chosen; notches — strength.
                    // ultra — also 60 Hz and no animations, blur and shadows (Rules.modes)
                    // right — game mode, like caelestia (Rules.store.game): no animations, blur, shadows and gaps, tearing
                    Row {
                        width: parent.width
                        spacing: 12
                        Rectangle {
                            id: modes
                            width: parent.width - game.width - 12
                            height: 54
                            radius: Theme.corner(27)
                            color: Theme.tile("quick")
                            readonly property real cell: (width - 12) / Rules.modeCount
                            Rectangle {
                                x: 6 + modes.cell * Rules.mode
                                y: 6
                                width: modes.cell
                                height: parent.height - 12
                                radius: height / 2
                                color: Theme.fg
                                Behavior on x { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
                            }
                            Repeater {
                                model: Rules.modeCount
                                Item {
                                    id: mc
                                    required property int index
                                    readonly property bool on: Rules.mode === index
                                    x: 6 + modes.cell * index
                                    width: modes.cell
                                    height: modes.height
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 8
                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            readonly property var modeIcons: ["\u{F04C6}", "\u{F04C6}", "\u{F04C7}", "\u{F04C5}"]
                                            text: modeIcons[mc.index] ?? "\u{F04C5}"
                                            font.pixelSize: 16
                                            color: mc.on ? Theme.ink : Theme.fg
                                        }
                                        Lb { anchors.verticalCenter: parent.verticalCenter; text: Rules.modes[mc.index].short; color: mc.on ? Theme.ink : Theme.grey }
                                    }
                                    TapHandler { onTapped: { root.pin(); Rules.setMode(mc.index); } }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                }
                            }
                        }
                        Rectangle {
                            id: game
                            width: 54
                            height: 54
                            radius: 27
                            color: Rules.store.game ? Theme.fg : Theme.tile("quick")
                            Behavior on color { ColorAnimation { duration: Theme.t } }
                            Icon { anchors.centerIn: parent; text: "\u{F0297}"; font.pixelSize: 22; color: Rules.store.game ? Theme.ink : Theme.fg }
                            TapHandler { onTapped: { root.pin(); Rules.store.game = !Rules.store.game; } }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                    }

                    // mini-player
                    Rectangle {
                        visible: !!Media.player
                        width: parent.width
                        height: 86
                        radius: Theme.corner(30)
                        color: Theme.tile("quick")
                        Art { id: mart; x: 12; anchors.verticalCenter: parent.verticalCenter; width: 62; height: 62; step: 4; url: Media.player?.trackArtUrl ?? "" }
                        Column {
                            anchors { left: mart.right; leftMargin: 16; right: mctl.left; rightMargin: 16; verticalCenter: parent.verticalCenter }
                            Text { textFormat: Text.PlainText; width: parent.width; maximumLineCount: 1; elide: Text.ElideRight; text: Media.title || "Nothing on"; font { family: Theme.ui; pixelSize: 16; weight: Font.DemiBold } color: Theme.fg }
                            Text { textFormat: Text.PlainText; width: parent.width; maximumLineCount: 1; elide: Text.ElideRight; text: Media.artist; font { family: Theme.ui; pixelSize: 13 } color: Theme.grey }
                        }
                        Controls { id: mctl; anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter } size: 20; play: 44 }
                    }

                    Item {
                        width: parent.width
                        height: 20
                        Lb {
                            x: 6
                            text: root.noteSel >= 0 && Notes.list.length > 0
                                ? `notifications · ${root.noteSel + 1}/${Notes.list.length}`
                                : `notifications · ${Notes.list.length}`
                        }
                        Lb {
                            anchors.right: parent.right
                            rightPadding: 6
                            visible: Notes.list.length > 0
                            text: "clear all"
                            color: Theme.fg
                            TapHandler { onTapped: { root.pin(); Notes.clear(); } }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                    }

                    // notification cards, fresh on top; doesn't fit — scroll
                    ListView {
                        id: notes
                        width: parent.width
                        height: Math.max(0, Math.min(shown, stage.height - 28 - 44 - y))
                        visible: shown > 0
                        // smooth — by content (clear all, dismiss); ceiling immediately: Picker or player above don't push header off screen
                        property real shown: contentHeight
                        Behavior on shown { enabled: Rules.moving; NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
                        clip: true
                        spacing: 10
                        model: root.noteModel
                        boundsBehavior: Flickable.StopAtBounds
                        maximumFlickVelocity: 6000
                        flickDeceleration: 1500

                        // Boost touchpad & wheel scroll in notification list (Hyprland scales touchpad by scroll_factor, e.g. 0.3)
                        MouseArea {
                            anchors.fill: parent
                            z: -1
                            acceptedButtons: Qt.NoButton
                            onWheel: e => {
                                const maxY = Math.max(notes.originY, notes.originY + notes.contentHeight - notes.height);
                                if (maxY <= notes.originY) { e.accepted = false; return; }
                                const touch = e.phase !== Qt.NoScrollPhase;
                                let dy = 0;
                                if (touch && e.pixelDelta.y !== 0) {
                                    const boost = Math.max(2.0, 1.4 / Math.max(0.1, Rules.store.scroll / 100));
                                    dy = e.pixelDelta.y * boost;
                                } else {
                                    dy = (e.angleDelta.y / 120) * (touch ? 180 : 140);
                                }
                                if (dy === 0) return;
                                notes.cancelFlick();
                                notes.contentY = Math.max(notes.originY, Math.min(maxY, notes.contentY - dy));
                            }
                        }

                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            readonly property var n: modelData
                            readonly property bool sel: root.noteSel === index
                            width: notes.width
                            height: body.height + 32
                            radius: Theme.corner(26)
                            color: sel ? Theme.s3 : Theme.tile("quick")
                            border {
                                width: sel && n.urgency === NotificationUrgency.Critical ? 2 : (n.urgency === NotificationUrgency.Critical || sel ? 1 : 0)
                                color: n.urgency === NotificationUrgency.Critical ? Theme.red : Theme.fg
                            }

                            Rectangle {
                                x: 18
                                y: 16
                                width: 42
                                height: 42
                                radius: 21
                                color: Theme.s3
                                Icon { anchors.centerIn: parent; text: "\u{F009A}"; visible: !nicon.visible }
                                Image {
                                    id: nicon
                                    anchors.centerIn: parent
                                    width: 24
                                    height: 24
                                    visible: status === Image.Ready
                                    source: n.appIcon ? Quickshell.iconPath(n.appIcon, true) : ""
                                    sourceSize: Qt.size(24, 24)
                                    layer.enabled: true
                                    layer.effect: Dm { step: 2 }
                                }
                            }
                            Column {
                                id: body
                                x: 74
                                y: 16
                                width: parent.width - x - 18
                                Lb { width: parent.width; elide: Text.ElideRight; text: `${n.appName || "app"} · ${Notes.ago(n, clock.date.getTime())}`; px: 11 }
                                Text { textFormat: Text.PlainText; width: parent.width; elide: Text.ElideRight; text: n.summary; font { family: Theme.ui; pixelSize: 15; weight: Font.DemiBold } color: Theme.fg }
                                Text {
                                    width: parent.width
                                    visible: !!n.body
                                    topPadding: 2
                                    wrapMode: Text.Wrap
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                    text: n.body
                                    font { family: Theme.ui; pixelSize: 14 }
                                    color: Theme.grey
                                }
                            }
                            // click — default action (if any) and remove. invoke() itself closes notification, and with it
                            // and this card — further only via its reference, and dismiss only if still alive
                            TapHandler { onTapped: root.activateNote(index) }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                        }
                    }
                }
            }
        }
    }
    // Hot strip: panel lies over it, cursor on it holds panel, like panel itself
    Item {
        anchors { right: parent.right; bottom: parent.bottom }
        width: 2
        height: Math.round(parent.height * 0.8)
        HoverHandler { id: edge }
    }

    // round button in header
    component Round: Rectangle {
        property string icon
        signal clicked
        width: 44
        height: 44
        radius: 22
        color: Theme.tile("quick")
        Icon { anchors.centerIn: parent; text: parent.icon }
        TapHandler { onTapped: { root.pin(); parent.clicked(); } }
    }
    // pill: on — white, text black. Click body — toggle on/off, click chevron or right click — networks/devices list
    component Pill: Rectangle {
        id: pill
        property bool on
        property bool picked
        signal menu
        property string icon
        property string name
        property string sub
        signal clicked
        width: (col.width - 12) / 2
        height: 76
        radius: Theme.corner(38)
        color: on ? Theme.fg : Theme.tile("quick")
        Behavior on color { ColorAnimation { duration: Theme.t } }
        Rectangle {
            id: pi
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            width: 52
            height: 52
            radius: 26
            color: pill.on ? Theme.ink : Theme.s3
            Icon { anchors.centerIn: parent; text: pill.icon; font.pixelSize: 22 }
        }
        Column {
            anchors { left: pi.right; leftMargin: 12; right: chevArea.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
            Text { text: pill.name; font { family: Theme.ui; pixelSize: 16; weight: Font.DemiBold } color: pill.on ? Theme.ink : Theme.fg }
            Text {
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: pill.sub
                font { family: Theme.mono; pixelSize: 11; letterSpacing: 0.9; capitalization: Font.AllUppercase }
                color: pill.on ? Theme.ink : Theme.fg
                opacity: 0.6
            }
        }
        Item {
            id: chevArea
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
            width: 52
            Icon {
                id: chev
                anchors.centerIn: parent
                text: "\u{F0140}"
                font.pixelSize: 18
                color: pill.on ? Theme.ink : Theme.fg
                opacity: pill.picked ? 1 : 0.4
                rotation: pill.picked ? 180 : 0
                Behavior on rotation { NumberAnimation { duration: Theme.t; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.glide } }
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    root.pin();
                    pill.menu();
                }
            }
        }
        MouseArea {
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: chevArea.left }
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onClicked: mouse => {
                root.pin();
                if (mouse.button === Qt.RightButton) {
                    pill.menu();
                } else {
                    pill.clicked();
                }
            }
        }
    }
    // round tile 68: on — white circle. Right click — menu (for record — recording settings), open — white label
    component Tile: Column {
        id: tile
        property bool on
        property bool picked
        signal menu
        property string icon
        property string name
        signal clicked
        width: col.width / 4
        spacing: 8
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 68
            height: 68
            radius: 34
            color: tile.on ? Theme.fg : Theme.tile("quick")
            Behavior on color { ColorAnimation { duration: Theme.t } }
            Icon { anchors.centerIn: parent; text: tile.icon; font.pixelSize: 24; color: tile.on ? Theme.ink : Theme.fg }
            TapHandler { onTapped: { root.pin(); tile.clicked(); } }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { root.pin(); tile.menu(); } }
        }
        Lb { anchors.horizontalCenter: parent.horizontalCenter; text: tile.name; px: 10; color: tile.picked ? Theme.fg : Theme.grey }
    }
    // slider: filled part — white pill with icon, empty — row of dots
    component Slider: Rectangle {
        id: sl
        property real value
        property string icon
        signal moved(real v)
        readonly property real shown: area.pressed ? area.v : value
        width: col.width
        height: 54
        radius: Theme.corner(27)
        color: Theme.tile("quick")
        // empty part — dots step 11. Not svg-tile: it rasterizes at 11px and smears with canvas scale
        Row {
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 11 - 2.8
            Repeater {
                model: Math.max(0, Math.floor((sl.width - 20) / 11) + 1)
                Rectangle { width: 2.8; height: 2.8; radius: 1.4; color: Theme.mute }
            }
        }
        Rectangle {
            width: Math.max(height, sl.width * sl.shown)
            height: parent.height
            radius: Theme.corner(27)
            color: Theme.fg
            Icon { x: 18; anchors.verticalCenter: parent.verticalCenter; text: sl.icon; font.pixelSize: 21; color: Theme.ink }
        }
        Rectangle {
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            width: val.width + 16
            height: val.height + 8
            radius: Theme.corner(10)
            color: Theme.s2
            Lb { id: val; anchors.centerIn: parent; text: Math.round(sl.shown * 100) }
        }
        MouseArea {
            id: area
            property real v
            property real wacc: 0
            anchors.fill: parent
            preventStealing: true
            function set(x) { v = Math.max(0, Math.min(1, x / width)); sl.moved(v); }
            // pin on release: in panel opened by hover it gives keyboard (None → Exclusive), and Hyprland on this
            // releases all mouse buttons — first drag after peek reached click point and broke
            onPressed: e => set(e.x)
            onPositionChanged: e => set(e.x)
            onReleased: root.pin()
            // wheel: notch — 5 %, touchpad (it has gesture phase, wheel doesn't) four times slower, else swipe — half scale.
            // Accumulate to 2 %: tiny touchpad steps eaten by highlight rounding, and each would launch brightnessctl.
            // Without pin: scroll — not click, panel from edge closes itself and doesn't grab keyboard. Direction — fingers',
            // as Slider in Qt: natural scroll (inverted) doesn't flip, right and away — more
            onWheel: e => {
                wacc += (e.inverted ? -1 : 1) * (e.angleDelta.y || -e.angleDelta.x) / 120 * 0.05 * (e.phase === Qt.NoScrollPhase ? 1 : 0.25);
                if (Math.abs(wacc) < 0.02)
                    return;
                sl.moved(Math.max(0, Math.min(1, sl.shown + wacc)));
                wacc = 0;
            }
        }
    }
}
