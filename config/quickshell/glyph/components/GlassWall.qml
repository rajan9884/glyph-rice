import QtQuick
import QtQuick.Effects
import qs
import qs.settings

// Pre-blurred mini wallpaper copy (320×H, live: false) for native Lucent glass.
// Computed once on wallpaper load/change (0 ms per frame instead of Hyprland blur on 2880×1800 @ 120 Hz)
Item {
    id: root

    property bool active: false
    property string screenName: ""
    property real screenW: 1920
    property real screenH: 1080
    readonly property string wallPath: Theme.wallSrc(Theme.scr(screenName, "wall"))
    readonly property bool want: active && !!wallPath && Rules.blurOn
    readonly property alias source: src
    property bool ready: false

    width: 320
    height: Math.max(1, Math.round(320 * screenH / Math.max(1, screenW)))
    // keep container visible: true so MultiEffect renders; host hides via ShaderEffectSource(hideSource: true)

    onWantChanged: {
        ready = false;
        if (want && img.status === Image.Ready) bake.restart();
    }
    onWallPathChanged: ready = false
    onHeightChanged: if (want && img.status === Image.Ready) bake.restart()
    Component.onCompleted: if (want && img.status === Image.Ready) bake.restart()

    Item {
        id: host
        anchors.fill: parent
        visible: root.want

        Image {
            id: img
            anchors.fill: parent
            visible: false
            source: root.want ? Theme.url(root.wallPath) : ""
            cache: false
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(Math.max(320, Math.round(root.height * 2)), Math.max(220, root.height))
            asynchronous: true
            onSourceChanged: if (status === Image.Ready && root.want) bake.restart()
            onStatusChanged: {
                if (status === Image.Ready && root.want) bake.restart();
                else if (status !== Image.Ready) root.ready = false;
            }
        }
        MultiEffect {
            anchors.fill: parent
            source: img
            blurEnabled: true
            blur: 0.85
            blurMax: 32
            autoPaddingEnabled: false
        }
    }

    ShaderEffectSource {
        id: src
        sourceItem: root.want ? host : null
        live: false
        hideSource: true
        smooth: true
    }

    Timer {
        id: bake
        interval: 16
        onTriggered: {
            if (!root.want || img.status !== Image.Ready) return;
            src.scheduleUpdate();
            root.ready = true;
        }
    }
}
