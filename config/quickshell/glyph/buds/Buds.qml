import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs
import qs.components

// Nothing / CMF headphones connected (Sys.buds) — card at bottom, like AirPods: slides in with spring, device glows
// as dot silhouette of Glyph and reveals into photo, charge rings light up in wave. Click — dismiss, auto hides in 6 s,
// hover holds. Photo — local buds/<device-name>.png, no file — icon
PanelWindow {
    id: root

    property string name
    property string hardwareName
    property bool useHardwareArt: false
    function slug(n) { return n.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, ""); }
    readonly property string artSlug: (useHardwareArt ? "" : slug(name)) || slug(hardwareName)
    readonly property string art: artSlug && (shown || t > 0) ? Quickshell.shellPath("buds/" + artSlug + ".png") : ""

    // show progress: t — card, lit — dot silhouette, pop — device settles into place, res — dots → photo
    property real t: 0
    property real lit: 0
    property real pop: 0
    property real res: 0
    property bool shown: false

    // headphones already connected at shell start — don't show
    property bool armed: false
    Timer { running: true; interval: 3000; onTriggered: root.armed = true }
    Connections {
        target: Sys
        function onBudsChanged() { if (Sys.buds && root.armed) root.show(); }
    }

    function show() {
        outA.stop();
        shown = false;
        t = lit = pop = res = 0;
        name = Sys.buds.name;
        hardwareName = Sys.buds.deviceName || name;
        useHardwareArt = false;
        shown = true;
        inA.restart();
    }
    function hide() {
        if (!shown) return;
        shown = false;
        inA.stop();
        outA.restart();
    }

    ParallelAnimation {
        id: inA
        NumberAnimation { target: root; property: "t"; to: 1; duration: 600; easing.type: Easing.OutBack; easing.overshoot: 1 }
        SequentialAnimation {
            PauseAnimation { duration: 150 }
            ParallelAnimation {
                NumberAnimation { target: root; property: "lit"; to: 1; duration: 300 }
                NumberAnimation { target: root; property: "pop"; to: 1; duration: 750; easing.type: Easing.OutBack }
            }
        }
        SequentialAnimation {
            PauseAnimation { duration: 800 }
            NumberAnimation { target: root; property: "res"; to: 1; duration: 700; easing.type: Easing.InOutSine }
        }
    }
    NumberAnimation { id: outA; target: root; property: "t"; to: 0; duration: 380; easing.type: Easing.InCubic }
    Timer { interval: 6000; running: root.shown && !hov.hovered; onTriggered: root.hide() }

    // light bob while visible
    property real bob: 0
    SequentialAnimation on bob {
        running: root.visible
        loops: Animation.Infinite
        NumberAnimation { from: 0; to: 1; duration: 1600; easing.type: Easing.InOutSine }
        NumberAnimation { from: 1; to: 0; duration: 1600; easing.type: Easing.InOutSine }
    }

    visible: t > 0
    anchors.bottom: true
    implicitWidth: Math.ceil(460 * Theme.s)
    implicitHeight: Math.ceil(520 * Theme.s)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    mask: Region { item: card }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "glyph-buds"

    readonly property real screenW: (screen?.width ?? Quickshell.screens[0]?.width ?? 1920) / Theme.s
    readonly property real screenH: (screen?.height ?? Quickshell.screens[0]?.height ?? 1080) / Theme.s
    GlassWall {
        id: budsGlass
        active: Theme.isGlass("island") && root.visible
        screenName: root.screen?.name ?? ""
        screenW: root.screenW
        screenH: root.screenH
    }

    Stage {
        Rectangle {
            id: card
            x: 20
            // window with top slack (40) for spring overshoot; t = 0 — card fully below screen edge
            y: 40 + (1 - root.t) * 480
            width: 420
            height: 456
            radius: Theme.corner(44)
            color: budsGlass.ready ? "transparent" : Theme.surf("island", false)
            border { width: budsGlass.ready ? 0 : 1; color: Theme.rim("island") }
            Glass {
                wall: budsGlass
                part: "island"
                rad: card.radius
                rx: (root.screenW - 460) / 2 + card.x
                ry: root.screenH - 520 + card.y
                sw: root.screenW
                sh: root.screenH
            }
            opacity: Math.min(1, root.t * 1.5)

            HoverHandler { id: hov }
            TapHandler { onTapped: root.hide() }

            Lb { anchors.horizontalCenter: parent.horizontalCenter; y: 28; text: "connected"; px: 11 }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 46
                text: root.name
                textFormat: Text.PlainText
                font { family: Theme.ui; pixelSize: 22; weight: Font.DemiBold }
                color: Theme.fg
            }

            Item {
                id: hero
                y: 84
                width: parent.width
                height: 230

                Orb { anchors.centerIn: parent; scale: 280 / 1100 }

                Item {
                    id: dev
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -6 * root.bob
                    width: 190
                    height: 220
                    scale: 0.7 + 0.3 * root.pop
                    rotation: -10 * (1 - root.pop)

                    // silhouette: white LED dots (black in light theme), fade while photo reveals
                    Item {
                        anchors.fill: parent
                        visible: photo.status === Image.Ready && opacity > 0
                        opacity: root.lit * (1 - root.res)
                        layer.enabled: visible
                        layer.effect: Dm { step: 6 }
                        Image {
                            anchors.fill: parent
                            source: photo.source
                            sourceSize: photo.sourceSize
                            fillMode: Image.PreserveAspectFit
                            mipmap: true
                            layer.enabled: true
                            layer.effect: MultiEffect { brightness: Theme.light ? -1 : 1 }
                        }
                    }
                    Image {
                        id: photo
                        anchors.fill: parent
                        source: root.art
                        sourceSize: Qt.size(width, height)
                        onStatusChanged: if (status === Image.Error && root.slug(root.hardwareName) !== root.artSlug) root.useHardwareArt = true
                        fillMode: Image.PreserveAspectFit
                        mipmap: true
                        opacity: root.res
                    }
                    Icon {
                        anchors.centerIn: parent
                        visible: photo.status === Image.Error || photo.status === Image.Null
                        text: "\u{F02CB}"
                        font.pixelSize: 120
                        opacity: root.lit
                    }
                }
            }

            // charge: left, right, case (case — only when headphones in case), full-size — one bat. Empty until ear responds
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 330
                spacing: 34
                Repeater {
                    model: Sys.earBat
                    Column {
                        id: bat
                        required property string modelData
                        readonly property real v: Sys.ear?.[modelData] ?? 0
                        // own wave per ring: from zero to charge, numbers follow
                        property real k: 0
                        NumberAnimation on k { from: 0; to: 1; duration: 900; easing.type: Easing.OutCubic }
                        spacing: 8
                        Item {
                            width: 84
                            height: 84
                            Ring { anchors.fill: parent; n: 32; dot: 5; f: bat.v / 100 * bat.k }
                            Num { anchors.centerIn: parent; text: Math.round(bat.v * bat.k); font.pixelSize: 30 }
                        }
                        Lb { anchors.horizontalCenter: parent.horizontalCenter; text: bat.modelData; px: 11 }
                    }
                }
            }
        }
    }
}
