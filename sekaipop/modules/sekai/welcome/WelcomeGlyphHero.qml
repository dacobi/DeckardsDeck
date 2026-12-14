import QtQuick
import qs.modules.common
import "../../common/functions/WelcomeMath.js" as WM

// Page 2 hero ("The Cyberdeck"): a procedural Blade Runner / Cyberpunk 2.5D
// Cyberdeck terminal unit with chamfered obsidian chassis, neon corner L-brackets,
// twin industrial vent grills, tactical visor scanline, live command console,
// and four miniature HUD deck modules (Quick, Apps, Wallpapers, Audio/Overview).
//
// Keeps the exact property surface expected by WelcomePage.qml (`unit`, `reveal`,
// `idle`, `idling`, `glyph`, `glyphFill`).
Item {
    id: root

    property real unit: 1
    property real reveal: 0
    property real idle: 0
    property bool idling: false
    property string glyph: "terminal"
    property int glyphFill: 0
    property color fill: Qt.color(Theme.pal.A)
    property color accent2: Qt.color(Theme.pal.C || "#9d176d")
    property color accentMint: Qt.color(Theme.pal.B || "#38bdf8")
    property color ink: Qt.color("#05070d")

    readonly property real u: root.unit
    readonly property real landed: WM.stagger(root.reveal, 0, 1, 0.42)
    readonly property real built: WM.easeOutCubic(WM.clamp01((root.reveal - 0.36) / 0.44))
    readonly property real scanPhase: root.idling ? ((root.idle / (Math.PI * 2)) % 1.0) : 0.25
    readonly property real floatY: root.idling ? Math.sin(root.idle) * 3.5 * root.u : 0

    width: 364 * root.u
    height: 228 * root.u

    Item {
        id: deckRig

        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - root.landed) * 26 * root.u + root.floatY
        width: 348 * root.u
        height: 214 * root.u
        opacity: Math.min(1, root.landed * 3)
        scale: WM.easeOutBack(root.landed)
        transformOrigin: Item.Center

        // 2.5D extruded dark-magenta drop bevel
        Rectangle {
            x: 8 * root.u
            y: 8 * root.u
            width: parent.width
            height: parent.height
            radius: 4 * root.u
            color: Qt.rgba(root.accent2.r, root.accent2.g, root.accent2.b, 0.36)
            border.width: Math.max(1, 1.5 * root.u)
            border.color: Qt.rgba(root.accent2.r, root.accent2.g, root.accent2.b, 0.72)
            opacity: root.built
            antialiasing: true
        }

        // Main dark obsidian Cyberdeck chassis
        Rectangle {
            id: chassis

            anchors.fill: parent
            radius: 4 * root.u
            color: "#090f18"
            border.width: Math.max(1.5, 2 * root.u)
            border.color: root.fill
            antialiasing: true

            // Top glowing cyan rail
            Rectangle {
                x: 2 * root.u
                y: 2 * root.u
                width: parent.width - 4 * root.u
                height: Math.max(2, 3 * root.u)
                color: root.fill
                opacity: 0.9
            }

            // Bottom dark-magenta telemetry rail
            Rectangle {
                x: 2 * root.u
                y: parent.height - Math.max(2, 4 * root.u)
                width: parent.width - 4 * root.u
                height: Math.max(2, 2.5 * root.u)
                color: root.accent2
                opacity: 0.9
            }

            // Right-edge industrial side bevel with twin speaker/cooling vent grills
            Item {
                id: sideBevel
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.margins: 6 * root.u
                width: 14 * root.u

                Rectangle {
                    anchors.fill: parent
                    radius: 2 * root.u
                    color: "#050910"
                    border.width: 1
                    border.color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.25)
                }

                // Upper vent grill
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 14 * root.u
                    spacing: 4 * root.u
                    Repeater {
                        model: 5
                        Rectangle {
                            width: 8 * root.u
                            height: Math.max(1.5, 2 * root.u)
                            radius: 1
                            color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.45)
                        }
                    }
                }

                // Mid status LED
                Rectangle {
                    anchors.centerIn: parent
                    width: 5 * root.u
                    height: 5 * root.u
                    radius: width / 2
                    color: root.accent2
                    opacity: root.idling ? (0.55 + 0.45 * Math.sin(root.idle * 2)) : 0.85
                }

                // Lower vent grill
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 14 * root.u
                    spacing: 4 * root.u
                    Repeater {
                        model: 5
                        Rectangle {
                            width: 8 * root.u
                            height: Math.max(1.5, 2 * root.u)
                            radius: 1
                            color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.45)
                        }
                    }
                }
            }

            // Holographic visor screen
            Rectangle {
                id: visor

                x: 10 * root.u
                y: 10 * root.u
                width: parent.width - 34 * root.u
                height: parent.height - 20 * root.u
                radius: 3 * root.u
                color: "#050a12"
                border.width: 1
                border.color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.42)
                clip: true

                // Subtle tactical grid
                Repeater {
                    model: 8
                    Rectangle {
                        required property int index
                        x: (index + 1) * (visor.width / 9)
                        y: 0
                        width: 1
                        height: visor.height
                        color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.06)
                    }
                }
                Repeater {
                    model: 5
                    Rectangle {
                        required property int index
                        x: 0
                        y: (index + 1) * (visor.height / 6)
                        width: visor.width
                        height: 1
                        color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.06)
                    }
                }

                // Animated horizontal holographic scanline
                Rectangle {
                    x: 0
                    y: root.scanPhase * (visor.height + 24 * root.u) - 24 * root.u
                    width: visor.width
                    height: 24 * root.u
                    opacity: root.built * 0.42
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: "transparent" }
                        GradientStop { position: 0.78; color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.24) }
                        GradientStop { position: 1.0; color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.65) }
                    }
                }

                // Visor header bar
                Item {
                    id: visorHeader
                    x: 10 * root.u
                    y: 8 * root.u
                    width: visor.width - 20 * root.u
                    height: 18 * root.u
                    opacity: root.built

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3 * root.u

                        Repeater {
                            model: 4
                            Rectangle {
                                width: 3 * root.u
                                height: 9 * root.u
                                color: root.accent2
                            }
                        }

                        Text {
                            leftPadding: 4 * root.u
                            anchors.verticalCenter: parent.verticalCenter
                            text: "CYBERDECK // MK-IV"
                            color: root.fill
                            font.family: Theme.monoFontFamily
                            font.pixelSize: Math.max(8, 9.5 * root.u)
                            font.weight: Font.Black
                            font.letterSpacing: 1.0 * root.u
                        }
                    }

                    // Signal strength bars + pulsing LED
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3 * root.u

                        Repeater {
                            model: 4
                            Rectangle {
                                required property int index
                                anchors.bottom: parent.bottom
                                width: 3 * root.u
                                height: (4 + index * 2.5) * root.u
                                color: index < 3 ? root.fill : root.accent2
                                opacity: 0.85
                            }
                        }
                    }
                }

                Rectangle {
                    x: 10 * root.u
                    y: 30 * root.u
                    width: visor.width - 20 * root.u
                    height: 1
                    color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.28)
                    opacity: root.built
                }

                // Split HUD body: Command Console (left) + Mini Deck Modules (right)
                Row {
                    x: 10 * root.u
                    y: 38 * root.u
                    width: visor.width - 20 * root.u
                    height: visor.height - 48 * root.u
                    spacing: 10 * root.u
                    opacity: root.built

                    // Left pane: Command Console
                    Rectangle {
                        id: consolePane
                        width: Math.floor((parent.width - parent.spacing) * 0.50)
                        height: parent.height
                        radius: 2 * root.u
                        color: "#03070d"
                        border.width: 1
                        border.color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.32)

                        Column {
                            anchors.fill: parent
                            anchors.margins: 8 * root.u
                            spacing: 7 * root.u

                            // Terminal prompt line
                            Row {
                                spacing: 4 * root.u
                                Text {
                                    text: ">_"
                                    color: root.accent2
                                    font.family: Theme.monoFontFamily
                                    font.pixelSize: Math.max(9, 11 * root.u)
                                    font.weight: Font.Black
                                }
                                Text {
                                    text: "DECKARD.OS"
                                    color: root.fill
                                    font.family: Theme.monoFontFamily
                                    font.pixelSize: Math.max(8, 10 * root.u)
                                    font.weight: Font.ExtraBold
                                    font.letterSpacing: 0.6 * root.u
                                }
                                Rectangle {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 5 * root.u
                                    height: 10 * root.u
                                    color: root.fill
                                    opacity: root.idling ? (Math.sin(root.idle * 3) > 0 ? 0.95 : 0.15) : 0.9
                                }
                            }

                            Rectangle {
                                width: parent.width
                                height: 1
                                color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.2)
                            }

                            // Boot telemetry rows
                            Repeater {
                                model: [
                                    { key: "QUICK.CTL", tag: "ON", hot: false },
                                    { key: "APP.INDEX", tag: "ON", hot: false },
                                    { key: "WALL.SYNC", tag: "OK", hot: true },
                                    { key: "HUD.DECK",  tag: "OK", hot: false }
                                ]

                                Item {
                                    required property var modelData
                                    required property int index
                                    width: consolePane.width - 16 * root.u
                                    height: 13 * root.u
                                    opacity: WM.clamp01((root.built - index * 0.12) / 0.4)

                                    Text {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData.key
                                        color: Qt.rgba(0.84, 0.94, 1.0, 0.78)
                                        font.family: Theme.monoFontFamily
                                        font.pixelSize: Math.max(7, 8.5 * root.u)
                                        font.weight: Font.Bold
                                    }

                                    Text {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "[" + modelData.tag + "]"
                                        color: modelData.hot ? root.accent2 : root.accentMint
                                        font.family: Theme.monoFontFamily
                                        font.pixelSize: Math.max(7, 8.5 * root.u)
                                        font.weight: Font.Black
                                    }
                                }
                            }

                            // Bottom telemetry progress bar
                            Rectangle {
                                width: parent.width
                                height: 5 * root.u
                                radius: 1
                                color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.16)

                                Rectangle {
                                    width: parent.width * (0.72 + 0.12 * (root.idling ? Math.sin(root.idle) : 0))
                                    height: parent.height
                                    radius: 1
                                    color: root.fill
                                }

                                Rectangle {
                                    anchors.right: parent.right
                                    width: 14 * root.u
                                    height: parent.height
                                    radius: 1
                                    color: root.accent2
                                }
                            }
                        }
                    }

                    // Right pane: 2x2 miniature Cyberdeck module tiles
                    Grid {
                        id: modGrid
                        width: parent.width - consolePane.width - parent.spacing
                        height: parent.height
                        columns: 2
                        spacing: 6 * root.u
                        readonly property real tileW: Math.floor((width - spacing) / 2)
                        readonly property real tileH: Math.floor((height - spacing) / 2)

                        // Module 1: Quick Controls (mini sliders)
                        Rectangle {
                            width: modGrid.tileW
                            height: modGrid.tileH
                            radius: 2 * root.u
                            color: "#06101b"
                            border.width: 1
                            border.color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.38)

                            Column {
                                anchors.fill: parent
                                anchors.margins: 6 * root.u
                                spacing: 7 * root.u

                                Text {
                                    text: "CTRL"
                                    color: root.fill
                                    font.family: Theme.monoFontFamily
                                    font.pixelSize: Math.max(6, 7.5 * root.u)
                                    font.weight: Font.Black
                                }

                                Repeater {
                                    model: [0.76, 0.48, 0.88]
                                    Rectangle {
                                        required property real modelData
                                        required property int index
                                        width: parent.width
                                        height: 4 * root.u
                                        radius: 1
                                        color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.18)

                                        Rectangle {
                                            width: parent.width * modelData
                                            height: parent.height
                                            radius: 1
                                            color: index === 1 ? root.accent2 : root.fill
                                        }
                                    }
                                }
                            }
                        }

                        // Module 2: Apps grid (3x2 neon nodes)
                        Rectangle {
                            width: modGrid.tileW
                            height: modGrid.tileH
                            radius: 2 * root.u
                            color: "#06101b"
                            border.width: 1
                            border.color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.38)

                            Column {
                                anchors.fill: parent
                                anchors.margins: 6 * root.u
                                spacing: 5 * root.u

                                Text {
                                    text: "APPS"
                                    color: root.fill
                                    font.family: Theme.monoFontFamily
                                    font.pixelSize: Math.max(6, 7.5 * root.u)
                                    font.weight: Font.Black
                                }

                                Grid {
                                    columns: 3
                                    spacing: 4 * root.u
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    Repeater {
                                        model: 6
                                        Rectangle {
                                            required property int index
                                            width: 11 * root.u
                                            height: 11 * root.u
                                            radius: 1.5 * root.u
                                            color: index === 4
                                                ? Qt.rgba(root.accent2.r, root.accent2.g, root.accent2.b, 0.65)
                                                : Qt.rgba(root.fill.r, root.fill.g, root.fill.b, index === 0 ? 0.65 : 0.25)
                                            border.width: 1
                                            border.color: index === 4 ? root.accent2 : root.fill
                                        }
                                    }
                                }
                            }
                        }

                        // Module 3: Wallpapers (mini cyber skyline frame)
                        Rectangle {
                            width: modGrid.tileW
                            height: modGrid.tileH
                            radius: 2 * root.u
                            color: "#06101b"
                            border.width: 1
                            border.color: Qt.rgba(root.accent2.r, root.accent2.g, root.accent2.b, 0.55)

                            Column {
                                anchors.fill: parent
                                anchors.margins: 6 * root.u
                                spacing: 4 * root.u

                                Text {
                                    text: "WALL"
                                    color: root.accent2
                                    font.family: Theme.monoFontFamily
                                    font.pixelSize: Math.max(6, 7.5 * root.u)
                                    font.weight: Font.Black
                                }

                                Rectangle {
                                    width: parent.width
                                    height: parent.height - 14 * root.u
                                    radius: 1.5 * root.u
                                    color: "#0b0916"
                                    border.width: 1
                                    border.color: Qt.rgba(root.accent2.r, root.accent2.g, root.accent2.b, 0.5)
                                    clip: true

                                    // Horizon glow disc
                                    Rectangle {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: parent.height * 0.22
                                        width: 16 * root.u
                                        height: 16 * root.u
                                        radius: width / 2
                                        color: root.accent2
                                        opacity: 0.72
                                    }

                                    // Mini skyline bars
                                    Row {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.margins: 2 * root.u
                                        spacing: 2 * root.u
                                        Repeater {
                                            model: [0.45, 0.75, 0.55, 0.90, 0.60, 0.40]
                                            Rectangle {
                                                required property real modelData
                                                anchors.bottom: parent.bottom
                                                width: Math.max(3, 5.5 * root.u)
                                                height: parent.parent.height * 0.52 * modelData
                                                color: root.fill
                                                opacity: 0.8
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Module 4: Live Audio / HUD Spectrum
                        Rectangle {
                            width: modGrid.tileW
                            height: modGrid.tileH
                            radius: 2 * root.u
                            color: "#06101b"
                            border.width: 1
                            border.color: Qt.rgba(root.fill.r, root.fill.g, root.fill.b, 0.38)

                            Column {
                                anchors.fill: parent
                                anchors.margins: 6 * root.u
                                spacing: 4 * root.u

                                Text {
                                    text: "SPEC"
                                    color: root.accentMint
                                    font.family: Theme.monoFontFamily
                                    font.pixelSize: Math.max(6, 7.5 * root.u)
                                    font.weight: Font.Black
                                }

                                Item {
                                    width: parent.width
                                    height: parent.height - 14 * root.u

                                    Row {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: parent.bottom
                                        spacing: 3 * root.u

                                        Repeater {
                                            model: 6
                                            Rectangle {
                                                required property int index
                                                readonly property real wave: root.idling
                                                    ? (0.35 + 0.60 * Math.abs(Math.sin(root.idle * 1.5 + index * 0.95)))
                                                    : (0.4 + 0.45 * ((index * 37) % 10) / 10)
                                                anchors.bottom: parent.bottom
                                                width: 5 * root.u
                                                height: Math.max(4 * root.u, parent.parent.height * wave)
                                                radius: 1
                                                color: index % 3 === 2 ? root.accent2 : root.fill
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Four protruding cyberpunk corner L-brackets
            Repeater {
                model: 4
                Item {
                    required property int index
                    readonly property bool isR: index === 1 || index === 3
                    readonly property bool isB: index === 2 || index === 3
                    readonly property real len: 16 * root.u
                    readonly property real thk: Math.max(2, 3 * root.u)
                    x: isR ? chassis.width - len + 4 * root.u : -4 * root.u
                    y: isB ? chassis.height - len + 4 * root.u : -4 * root.u
                    width: len
                    height: len
                    opacity: root.built

                    Rectangle {
                        x: 0
                        y: isB ? parent.height - thk : 0
                        width: parent.width
                        height: thk
                        color: root.fill
                    }
                    Rectangle {
                        x: isR ? parent.width - thk : 0
                        y: 0
                        width: thk
                        height: parent.height
                        color: root.fill
                    }
                }
            }
        }
    }
}
