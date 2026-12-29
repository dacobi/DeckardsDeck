import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.modules.common

// Shared building block: a thick navy outline with a white "ring"
// gap between the outline and the actual colored fill, sitting on a
// flat offset "hard" shadow. Confirmed straight from the current
// Figma file — every pill in the bar uses this exact three-layer
// structure (outline -> white ring -> color), just with different
// ring widths (8px is the default everywhere except Media, which
// uses 5px). Set fillColor for a flat fill or fillGradient for the
// cyan/mint gradient pills; the ring itself is plain white unless a
// caller sets ringColorTop/ringColorBottom (the dock's hover/running
// glow — see Dock.qml). Anything declared inside a Pill lands on top
// of the fill.
//
// Inside a bar drawn in the Capsule style (see `capsule` below) all of that is
// dropped: the pill is one flat, fully rounded chip with no outline, ring or shadow.
// On a flat bar it is Theme.capChipHeight tall and centred in whatever box the caller
// gave it; on a standing bar (`capsuleV`) it is the whole box (less the shadow's room at
// the bottom), so the two-line texts have room.
//
// A popup card that hangs off a Capsule bar is not inside the bar, so it cannot
// find `capsuleBar` up the tree. Its owner (SekaiPopup, TrayPopups) sets
// `capRim` instead: the card keeps its own shape but takes the bar's colours --
// outline = the bar's rim, hard shadow = the bar's shadow, ring and fill = the
// bar's body.
Item {
    id: root

    // This monitor's theme: Theme.of() gives the shell's own unless the monitor has one.
    readonly property var mt: Theme.of(QsWindow.window)

    // Style mode: defaults to the shell's mt.edgy, or can be overridden per-component
    // (e.g. QuickPanel's mt.quickEdgy).
    property bool edgy: mt.edgy
    property color borderColor: "transparent"
    // Which edge carries the cyberpunk stepped HUD notch on large cards:
    // "bottom" (default horizontal cards/bottom dock, bottom-right notch),
    // "top" (top-edge dock, top-left notch clinging to the top screen edge),
    // "right" (right-side vertical dock, vertical notch at bottom-right),
    // or "left" (left-side vertical dock, vertical notch at top-left).
    // All three keep universal TR & BL 45° cut corners and sharp TL & BR corners.
    property string hudNotchEdge: "bottom"
    readonly property bool hudVertical: root.hudNotchEdge === "left" || root.hudNotchEdge === "right"

    // Inside the Capsule bar (Theme.capsuleFor): draw as a flat chip instead.
    readonly property bool capsule: mt.capsuleFor(root)
    // ...on a bar standing on the left / right edge.
    readonly property bool capsuleV: root.capsule && mt.capsuleVerticalFor(root)
    // The width of a pill on a standing bar: the Capsule bar's chips are narrower.
    readonly property real barVWidth: root.capsule ? mt.capVChip : mt.barVPillWidth
    // A chip normally takes the capsule's chip colour. A pill whose colour means
    // something (a Discord call, the mic in use, updates waiting) sets this to keep
    // its own fillColor there.
    property bool capKeepsFill: false
    // A popup card under a Capsule bar: outline, shadow, ring and fill in the
    // bar's rim / shadow / body colours (Theme.capRim / capShade / capBody).
    property bool capRim: false
    // No background at all: no hard shadow, outline, ring or fill. Whatever is
    // declared inside the Pill is still drawn, and the Pill keeps its size, so
    // nothing round it moves. The dock's Transparent style (Dock.qml).
    property bool bare: false
    // No hard shadow: the cap sits flat (a press only dips it 1 px). The pill keeps
    // its size, so the room the shadow took stays empty. The dock's Capsule keys.
    property bool flat: false

    // Inside the Quick Panel / To-Do in the first dark mode: the classic look.
    readonly property bool classicScope: mt.classicFor(root)

    property color fillColor: classicScope ? mt.pSurface : mt.surface
    property Gradient fillGradient: null
    property real cornerRadius: height / 2
    readonly property real effectiveRadius: root.edgy
        ? Math.min(root.cornerRadius, (root.width >= 160 && root.height >= 50) ? mt.radiusOuter : mt.radiusInner)
        : root.cornerRadius
    property real ringWidth: root.edgy ? (mt.borderWidth + mt.whiteLine) : 8

    // A ring drawn over the outer edge of the fill (inside, so the pill does
    // not grow), for the flat cards whose ringWidth equals their outline and
    // so show no ring of their own. 0 = none. Cards pass Theme.cardRing.
    property real innerRing: 0

    // Outline thickness, and where the hard shadow sits. The bar's pills
    // only ever drop it straight down (shadowDy 4, shadowDx 0); the Quick
    // Panel's buttons cast it down-right and change all three between
    // their OFF and ON looks, which is why they're properties here.
    property real borderWidth: mt.borderWidth
    property real shadowDx: 0
    property real shadowDy: mt.shadowOffset

    // Ring color, as the top/bottom stops of a vertical gradient. Both
    // default to plain white, so every existing Pill (badges, QuickToggle,
    // the launcher's search pill) looks exactly like it always has — set
    // these when a Pill's *ring* itself needs to carry color, like the
    // dock's hover/running glow (see Dock.qml), rather than just its fill.
    property color ringColorTop: classicScope ? mt.pRingWhite : mt.ringWhite
    property color ringColorBottom: classicScope ? mt.pRingWhite : mt.ringWhite

    // The raised part of the pill — the size without its shadow.
    readonly property real capWidth: width - shadowDx
    readonly property real capHeight: height - shadowDy
    default property alias content: fill.data

    // Physical-button press state. Pill itself never listens for
    // clicks (callers each have their own MouseArea, with their own
    // hit-test shape) — bind this to that MouseArea's own "pressed"
    // so the cap below reacts to the real press/release, not just a
    // completed click.
    property bool pressed: false

    implicitHeight: mt.pillHeight + shadowDy

    // Cyberpunk HUD polygon geometry parameters (used when root.edgy is true).
    readonly property bool isHudCard: root.hudVertical
        ? (root.height >= 160 && root.width >= 54)
        : (root.width >= 160 && root.height >= 54)
    readonly property bool isHudKey: !root.isHudCard && (root.width >= 44 || root.height >= 26)
    readonly property real cutTR: root.isHudCard ? 14 : (root.isHudKey ? 7 : 3.5)
    readonly property real cutBL: root.isHudCard ? 12 : (root.isHudKey ? 6 : 3)
    readonly property real effCutTR: Math.max(0, Math.min(root.cutTR, root.capWidth * 0.45, root.capHeight * 0.45))
    readonly property real effCutBL: Math.max(0, Math.min(root.cutBL, root.capWidth * 0.45, root.capHeight * 0.45))
    readonly property real notchW: root.isHudCard
        ? Math.min(64, Math.round((root.hudVertical ? root.capHeight : root.capWidth) * 0.24))
        : 0
    readonly property real notchH: root.isHudCard ? 4 : 0

    // Fixed hard shadow — never moves. It's what the cap below either
    // reveals (raised) or fully covers (pressed).
    Rectangle {
        visible: !root.edgy && !root.capsule && !root.bare && !root.flat
        x: root.shadowDx
        y: root.shadowDy
        width: root.capWidth
        height: root.capHeight
        radius: root.effectiveRadius
        color: root.capRim ? mt.capShade
            : (root.classicScope ? mt.pLineShadow : mt.lineShadow)
        antialiasing: true
    }

    // Cyberpunk 2077 chamfered wireframe ghost shadow (when root.edgy is true).
    Shape {
        id: hudShadow
        preferredRendererType: Shape.CurveRenderer
        visible: root.edgy && !root.capsule && !root.bare && !root.flat && root.capWidth > 4 && root.capHeight > 4
        x: root.shadowDx
        y: root.shadowDy
        width: root.capWidth
        height: root.capHeight

        ShapePath {
            strokeWidth: 1.2
            strokeColor: root.capRim ? mt.capShade
                : Qt.rgba(mt.line.r, mt.line.g, mt.line.b, mt.dark ? 0.72 : 0.38)
            fillColor: Qt.rgba(0.02, 0.02, 0.05, mt.dark ? 0.78 : 0.28)
            startX: 0
            startY: 0
            PathLine {
                x: root.hudNotchEdge === "top"
                    ? Math.min(Math.max(0, hudShadow.width - root.effCutTR), root.notchW)
                    : (root.hudNotchEdge === "right"
                        ? Math.max(0, hudShadow.width - root.notchH - root.effCutTR)
                        : Math.max(0, hudShadow.width - root.effCutTR))
                y: 0
            }
            PathLine {
                x: root.hudNotchEdge === "top"
                    ? Math.min(Math.max(0, hudShadow.width - root.effCutTR), root.notchW + root.notchH)
                    : (root.hudNotchEdge === "right" ? hudShadow.width - root.notchH : hudShadow.width)
                y: root.hudNotchEdge === "top"
                    ? root.notchH
                    : Math.min(hudShadow.height, root.effCutTR)
            }
            PathLine {
                x: root.hudNotchEdge === "top"
                    ? Math.max(0, hudShadow.width - root.effCutTR)
                    : (root.hudNotchEdge === "right" ? hudShadow.width - root.notchH : hudShadow.width)
                y: root.hudNotchEdge === "top"
                    ? root.notchH
                    : (root.hudNotchEdge === "right"
                        ? Math.max(Math.min(hudShadow.height, root.effCutTR), hudShadow.height - root.notchW - root.notchH)
                        : hudShadow.height)
            }
            PathLine {
                x: root.hudNotchEdge === "top"
                    ? hudShadow.width
                    : (root.hudNotchEdge === "right"
                        ? hudShadow.width
                        : (root.hudNotchEdge === "left"
                            ? Math.min(hudShadow.width, root.notchH + root.effCutBL)
                            : Math.max(root.effCutBL, hudShadow.width - root.notchW)))
                y: root.hudNotchEdge === "top"
                    ? Math.min(hudShadow.height, root.notchH + root.effCutTR)
                    : (root.hudNotchEdge === "right"
                        ? Math.max(Math.min(hudShadow.height, root.effCutTR), hudShadow.height - root.notchW)
                        : hudShadow.height)
            }
            PathLine {
                x: root.hudNotchEdge === "top"
                    ? hudShadow.width
                    : (root.hudNotchEdge === "right"
                        ? hudShadow.width
                        : (root.hudNotchEdge === "left"
                            ? root.notchH
                            : Math.max(root.effCutBL, hudShadow.width - root.notchW - root.notchH)))
                y: root.hudNotchEdge === "top"
                    ? hudShadow.height
                    : (root.hudNotchEdge === "right"
                        ? hudShadow.height
                        : (root.hudNotchEdge === "left"
                            ? Math.max(Math.min(hudShadow.height, root.notchW + root.notchH), hudShadow.height - root.effCutBL)
                            : hudShadow.height - root.notchH))
            }
            PathLine {
                x: root.hudNotchEdge === "left" ? root.notchH : root.effCutBL
                y: (root.hudNotchEdge === "right" || root.hudNotchEdge === "top")
                    ? hudShadow.height
                    : (root.hudNotchEdge === "left"
                        ? Math.min(Math.max(0, hudShadow.height - root.effCutBL), root.notchW + root.notchH)
                        : hudShadow.height - root.notchH)
            }
            PathLine {
                x: 0
                y: (root.hudNotchEdge === "right" || root.hudNotchEdge === "top")
                    ? Math.max(0, hudShadow.height - root.effCutBL)
                    : (root.hudNotchEdge === "left"
                        ? Math.min(Math.max(0, hudShadow.height - root.effCutBL), root.notchW)
                        : Math.max(0, hudShadow.height - root.notchH - root.effCutBL))
            }
            PathLine {
                x: 0
                y: 0
            }
        }
    }

    // The "cap" — outline, white ring, colored fill, and anything a
    // caller declares inside this Pill (it all ends up inside "fill"
    // below, so it rides along) — moves as one unit. Resting, it sits
    // at y:0 with the shadow peeking out beneath by shadowOffset,
    // reading as raised. Pressed, it drops onto the shadow (y:
    // shadowOffset), exactly covering it so the offset disappears —
    // the button looks pushed flush into the surface. Releasing lets
    // it spring back past rest and settle, like a real keycap
    // popping back up.
    Item {
        id: surface
        // Capsule: the whole box wide, one chip tall, in the middle of it; a press
        // only dips it 1 px (there is no shadow to sink into).
        x: root.capsule ? 0 : (root.pressed && !root.flat ? root.shadowDx : 0)
        y: root.capsule ? (root.capsuleV ? 0 : (root.height - surface.height) / 2) + (root.pressed ? 1 : 0)
                        : (root.pressed ? (root.flat ? 1 : root.shadowDy) : 0)
        width: root.capsule ? root.width : root.capWidth
        height: root.capsule ? (root.capsuleV ? Math.max(0, root.height - root.shadowDy)
                                              : Math.min(root.height, mt.capChipHeight))
                             : root.capHeight

        Behavior on x {
            NumberAnimation {
                duration: root.pressed ? 80 : 260
                easing.type: root.pressed ? Easing.OutQuad : Easing.OutBack
                easing.overshoot: root.pressed ? 0 : 2.2
            }
        }

        Behavior on y {
            NumberAnimation {
                duration: root.pressed ? 80 : 260
                easing.type: root.pressed ? Easing.OutQuad : Easing.OutBack
                easing.overshoot: root.pressed ? 0 : 2.2
            }
        }

        Rectangle {
            id: face
            visible: !root.edgy && !root.capsule && !root.bare
            anchors.fill: parent
            radius: root.effectiveRadius
            border.width: root.borderWidth
            border.color: root.borderColor.a > 0 ? root.borderColor
                : (root.capRim ? mt.capRim : (root.classicScope ? mt.pLine : mt.line))
            antialiasing: true

            gradient: Gradient {
                GradientStop {
                    position: 0.0
                    color: root.capRim ? mt.capBody : root.ringColorTop
                    Behavior on color { ColorAnimation { duration: 150 } }
                }
                GradientStop {
                    position: 1.0
                    color: root.capRim ? mt.capBody : root.ringColorBottom
                    Behavior on color { ColorAnimation { duration: 150 } }
                }
            }
        }

        // Cyberpunk 2077 45° chamfered HUD polygon body (when root.edgy is true).
        // CurveRenderer passes fill/stroke colors as shader uniforms so dynamic color
        // flips (e.g. WorkspaceBadges active state) never leave stale vertex colors.
        Shape {
            id: hudFace
            preferredRendererType: Shape.CurveRenderer
            visible: root.edgy && !root.capsule && !root.bare && surface.width > 4 && surface.height > 4
            anchors.fill: parent

            readonly property bool customRing: root.ringColorTop !== (root.classicScope ? mt.pRingWhite : mt.ringWhite)
            readonly property color baseFill: root.capRim ? mt.capBody
                : (root.isHudCard && root.fillColor === mt.surface ? mt.hudSurface : root.fillColor)
            readonly property color strokeCol: root.borderColor.a > 0 ? root.borderColor
                : (root.capRim ? mt.capRim
                    : (hudFace.customRing ? root.ringColorTop
                        : (root.fillGradient !== null ? mt.accentCyan
                            : (root.isHudCard ? mt.surfaceRing : mt.line))))
            property color gradStart: hudFace.baseFill
            property color gradEnd: hudFace.baseFill

            function syncGradient() {
                const g = root.fillGradient
                if (g && g.stops && g.stops.length > 0) {
                    hudFace.gradStart = g.stops[0].color
                    hudFace.gradEnd = g.stops[g.stops.length - 1].color
                } else {
                    hudFace.gradStart = hudFace.baseFill
                    hudFace.gradEnd = hudFace.baseFill
                }
            }

            Component.onCompleted: hudFace.syncGradient()
            onBaseFillChanged: hudFace.syncGradient()

            Connections {
                target: root
                function onFillGradientChanged() { hudFace.syncGradient() }
            }

            Connections {
                target: root.mt
                function onAccentCyanChanged() { hudFace.syncGradient() }
                function onAccentMintChanged() { hudFace.syncGradient() }
                function onAccentPinkChanged() { hudFace.syncGradient() }
                function onAccentYellowChanged() { hudFace.syncGradient() }
                function onDarkChanged() { hudFace.syncGradient() }
            }

            readonly property LinearGradient hudGrad: LinearGradient {
                x1: 0
                y1: 0
                x2: hudFace.width
                y2: hudFace.height
                GradientStop { position: 0.0; color: hudFace.gradStart }
                GradientStop { position: 1.0; color: hudFace.gradEnd }
            }

            ShapePath {
                strokeWidth: root.isHudCard ? 1.6 : 1.3
                strokeColor: hudFace.strokeCol
                fillColor: root.fillGradient ? hudFace.gradStart : hudFace.baseFill
                fillGradient: root.fillGradient ? hudFace.hudGrad : null
                startX: 0
                startY: 0
                PathLine {
                    x: root.hudNotchEdge === "top"
                        ? Math.min(Math.max(0, hudFace.width - root.effCutTR), root.notchW)
                        : (root.hudNotchEdge === "right"
                            ? Math.max(0, hudFace.width - root.notchH - root.effCutTR)
                            : Math.max(0, hudFace.width - root.effCutTR))
                    y: 0
                }
                PathLine {
                    x: root.hudNotchEdge === "top"
                        ? Math.min(Math.max(0, hudFace.width - root.effCutTR), root.notchW + root.notchH)
                        : (root.hudNotchEdge === "right" ? hudFace.width - root.notchH : hudFace.width)
                    y: root.hudNotchEdge === "top"
                        ? root.notchH
                        : Math.min(hudFace.height, root.effCutTR)
                }
                PathLine {
                    x: root.hudNotchEdge === "top"
                        ? Math.max(0, hudFace.width - root.effCutTR)
                        : (root.hudNotchEdge === "right" ? hudFace.width - root.notchH : hudFace.width)
                    y: root.hudNotchEdge === "top"
                        ? root.notchH
                        : (root.hudNotchEdge === "right"
                            ? Math.max(Math.min(hudFace.height, root.effCutTR), hudFace.height - root.notchW - root.notchH)
                            : hudFace.height)
                }
                PathLine {
                    x: root.hudNotchEdge === "top"
                        ? hudFace.width
                        : (root.hudNotchEdge === "right"
                            ? hudFace.width
                            : (root.hudNotchEdge === "left"
                                ? Math.min(hudFace.width, root.notchH + root.effCutBL)
                                : Math.max(root.effCutBL, hudFace.width - root.notchW)))
                    y: root.hudNotchEdge === "top"
                        ? Math.min(hudFace.height, root.notchH + root.effCutTR)
                        : (root.hudNotchEdge === "right"
                            ? Math.max(Math.min(hudFace.height, root.effCutTR), hudFace.height - root.notchW)
                            : hudFace.height)
                }
                PathLine {
                    x: root.hudNotchEdge === "top"
                        ? hudFace.width
                        : (root.hudNotchEdge === "right"
                            ? hudFace.width
                            : (root.hudNotchEdge === "left"
                                ? root.notchH
                                : Math.max(root.effCutBL, hudFace.width - root.notchW - root.notchH)))
                    y: root.hudNotchEdge === "top"
                        ? hudFace.height
                        : (root.hudNotchEdge === "right"
                            ? hudFace.height
                            : (root.hudNotchEdge === "left"
                                ? Math.max(Math.min(hudFace.height, root.notchW + root.notchH), hudFace.height - root.effCutBL)
                                : hudFace.height - root.notchH))
                }
                PathLine {
                    x: root.hudNotchEdge === "left" ? root.notchH : root.effCutBL
                    y: (root.hudNotchEdge === "right" || root.hudNotchEdge === "top")
                        ? hudFace.height
                        : (root.hudNotchEdge === "left"
                            ? Math.min(Math.max(0, hudFace.height - root.effCutBL), root.notchW + root.notchH)
                            : hudFace.height - root.notchH)
                }
                PathLine {
                    x: 0
                    y: (root.hudNotchEdge === "right" || root.hudNotchEdge === "top")
                        ? Math.max(0, hudFace.height - root.effCutBL)
                        : (root.hudNotchEdge === "left"
                            ? Math.min(Math.max(0, hudFace.height - root.effCutBL), root.notchW)
                            : Math.max(0, hudFace.height - root.notchH - root.effCutBL))
                }
                PathLine {
                    x: 0
                    y: 0
                }
            }
        }

        // Subtle chamfered inner HUD outline on standard cyberpunk bar pills/keys
        CyberBox {
            id: hudInnerOutline
            visible: root.edgy && !root.capsule && !root.bare && !root.isHudCard && surface.width > 12 && surface.height > 12
            anchors.fill: parent
            anchors.margins: 2.5
            cutTR: Math.max(0, root.effCutTR - 2)
            cutBL: Math.max(0, root.effCutBL - 2)
            fillColor: "transparent"
            borderWidth: 0.9
            borderColor: Qt.alpha(mt.accentCyan, 0.18)
        }

        // Cyberpunk Capsule-mode pill chip: 45° chamfered TR & BL corners + matching inner outline
        CyberBox {
            id: capHudChip
            visible: root.edgy && root.capsule && !root.bare && surface.width > 4 && surface.height > 4
            anchors.fill: parent
            cutTR: 5
            cutBL: 4
            fillColor: root.capKeepsFill ? root.fillColor : mt.capChip
            borderWidth: 1.2
            borderColor: root.borderColor.a > 0 ? root.borderColor
                : (root.capKeepsFill ? mt.accentCyan : mt.hudBorder)

            CyberBox {
                visible: parent.width > 12 && parent.height > 12
                anchors.fill: parent
                anchors.margins: 2
                cutTR: 3.5
                cutBL: 2.5
                fillColor: "transparent"
                borderWidth: 0.8
                borderColor: Qt.alpha(mt.accentCyan, 0.16)
            }
        }

        Rectangle {
            id: fill
            anchors.fill: face
            anchors.margins: root.capsule ? 0 : root.ringWidth
            radius: root.capsule ? (root.edgy ? mt.radiusInner : Math.min(width, height) / 2) : Math.max(0, root.effectiveRadius - root.ringWidth)
            color: (root.bare || root.edgy) ? "transparent"
                : (root.capsule
                    ? (root.capKeepsFill ? root.fillColor : mt.capChip)
                    : (root.capRim ? mt.capBody
                        : (root.fillGradient ? "transparent" : root.fillColor)))
            gradient: (root.capsule || root.capRim || root.bare || root.edgy) ? null : root.fillGradient

            Behavior on color {
                ColorAnimation {
                    duration: 150
                }
            }
            antialiasing: true
        }

        // Cyberpunk 2077 HUD reticle grid & cohesive corner telemetry markers.
        Item {
            id: hudCorners
            anchors.fill: parent
            visible: root.edgy && !root.capsule && !root.bare && root.isHudCard

            CyberStripe {
                anchors.fill: parent
                anchors.leftMargin: root.hudNotchEdge === "left" ? 8 + root.notchH : 8
                anchors.rightMargin: root.hudNotchEdge === "right" ? 8 + root.notchH : 8
                anchors.topMargin: root.hudNotchEdge === "top" ? 8 + root.notchH : 8
                anchors.bottomMargin: root.hudNotchEdge === "bottom" ? 8 + root.notchH : 8
                mode: "grid"
                gridStep: 32
                crossSize: 2.5
                color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, mt.dark ? 0.08 : 0.06)
            }

            // Corner tick tucked inside the universal top-right 45° chamfer
            Rectangle {
                x: parent.width - (root.hudNotchEdge === "right" ? root.notchH : 0) - root.effCutTR - 8
                y: root.hudNotchEdge === "top" ? root.notchH + 4 : 4
                width: 4
                height: 2
                color: mt.accentCyan
                opacity: 0.85
            }

            // Stepped notch highlight bar (clings to whichever screen edge the notch sits on)
            Rectangle {
                x: root.hudNotchEdge === "right"
                    ? parent.width - 2
                    : (root.hudNotchEdge === "left"
                        ? 0
                        : (root.hudNotchEdge === "top"
                            ? 4
                            : Math.max(root.effCutBL + 8, parent.width - root.notchW)))
                y: root.hudNotchEdge === "right"
                    ? Math.max(root.effCutTR + 8, parent.height - root.notchW)
                    : (root.hudNotchEdge === "left"
                        ? 4
                        : (root.hudNotchEdge === "top" ? 0 : parent.height - 2))
                width: root.hudVertical ? 2 : Math.max(0, root.notchW - 6)
                height: root.hudVertical ? Math.max(0, root.notchW - 6) : 2
                color: mt.accentCyan
                opacity: 0.85
            }

            // Micro-telemetry serial number in bottom-left notch step
            Text {
                x: root.effCutBL + 6
                anchors.bottom: parent.bottom
                anchors.bottomMargin: root.notchH + 1
                visible: !root.hudVertical && parent.width >= 220 && parent.height >= 90
                text: "382 248 40270274 // HUD"
                font.family: "JetBrains Mono"
                font.pixelSize: 7
                font.weight: Font.Bold
                font.letterSpacing: 1.1
                color: Qt.rgba(mt.accentCyan.r, mt.accentCyan.g, mt.accentCyan.b, 0.55)
            }
        }

        // Above the fill and everything declared inside the Pill.
        Rectangle {
            anchors.fill: fill
            radius: fill.radius
            color: "transparent"
            border.width: root.innerRing
            border.color: root.capRim ? mt.capBody : root.ringColorTop
            visible: !root.edgy && root.innerRing > 0 && !root.capsule && !root.bare
            antialiasing: true
        }
    }
}
