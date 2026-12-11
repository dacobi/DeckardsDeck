import QtQuick

// Hosts the Deckard's Deck Matrix rain lockscreen face (LockMatrixSurface.qml).
// Both Lockscreen.qml (the real WlSessionLockSurface) and LockRing.qml (its copy
// that plays the lock/unlock shader transition) mount this host so they render the
// exact same shared Matrix rain state.
Item {
    id: root

    // The shared LockContext.
    required property var context
    property real uiScale: 1
    property string screenName: ""
    // True on the real lock surface; false on LockRing's transition texture copy.
    property bool interactive: true

    // False = the look is not built at all. LockRing.qml keeps one of these per monitor for the
    // whole life of the shell (to play the lock / unlock transition), and sets this to false
    // while idle / screensaver so the lockscreen tree is not kept alive. Default true: the real
    // lock surface (Lockscreen.qml) always wants it.
    property bool live: true

    // False while the face is still being constructed (LockMatrixSurface reports true immediately).
    readonly property bool wallpaperReady: face.item ? face.item.wallpaperReady : false

    Loader {
        id: face
        anchors.fill: parent
        active: root.live
        sourceComponent: matrixLook
    }

    Component {
        id: matrixLook

        LockMatrixSurface {
            context: root.context
            uiScale: root.uiScale
            screenName: root.screenName
            interactive: root.interactive
        }
    }
}
