import QtQuick
import QtQuick.Effects
import Quickshell
import qs.modules.common
import qs.modules.common.widgets

// Left column of the horizontal Bar-anchored Control Center popout.
// Preserves Deckard's Deck's UserCard HUD banner (custom framed banner or
// ZONE : SAFE // NC-77 grid), clock/date, live net speed, framed avatar,
// USER // @HOST readout, and action bar (Settings, Refresh, Edit, and the
// cyberpunk Power/Session strip toggle button).
Item {
    id: card

    readonly property var mt: Theme.of(QsWindow.window)

    property string clockText: "00:00"
    property string dateText: "Sun, 20 Sep"
    property string userName: "user"
    property string hostName: "deck"
    property real downloadBps: 0
    property real uploadBps: 0
    property bool editing: false
    property bool powerOpen: false
    property bool dockDecked: false
    property bool dockOpen: false
    property string screenName: ""

    signal settingsRequested()
    signal refreshRequested()
    signal editToggled()
    signal powerToggled()
    signal dockToggled()

    width: 340
    height: 360

    function fmtRate(bps) {
        if (bps >= 1048576)
            return (bps / 1048576).toFixed(1) + " MB/s"
        if (bps >= 1024)
            return Math.round(bps / 1024) + " KB/s"
        return Math.round(bps) + " B/s"
    }

    readonly property string bannerSource: PanelImages.banner
    readonly property string avatarSource: PanelImages.avatar
    readonly property var bannerFraming: PanelImages.framingFor("banner")
    readonly property var avatarFraming: PanelImages.framingFor("avatar")

    // Outer card shell
    CyberBox {
        anchors.fill: parent
        cutTR: 12
        cutBL: 12
        fillColor: Qt.rgba(0, 0, 0, 0.28)
        borderColor: Qt.rgba(card.mt.accentFrame.r, card.mt.accentFrame.g, card.mt.accentFrame.b, 0.65)
        borderWidth: 1.5
    }

    // ===== Top HUD Banner =====
    Item {
        id: banner
        x: 10
        y: 10
        width: card.width - 20
        height: 158
        clip: true

        // Default Cyberpunk HUD banner when no custom image is set
        Rectangle {
            anchors.fill: parent
            radius: 3
            visible: bannerImg.status !== Image.Ready
            gradient: Gradient {
                GradientStop { position: 0.0; color: card.mt.hudTint }
                GradientStop { position: 1.0; color: "#07080e" }
            }

            CyberStripe {
                anchors.fill: parent
                anchors.margins: 6
                mode: "grid"
                color: Qt.rgba(card.mt.accentCyan.r, card.mt.accentCyan.g, card.mt.accentCyan.b, 0.20)
                gap: 14
            }

            // ZONE : SAFE // NC-77 badge
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: 10
                anchors.bottomMargin: 10
                width: zoneTxt.implicitWidth + 16
                height: 22
                color: Qt.rgba(0.04, 0.05, 0.08, 0.84)
                border.width: 1
                border.color: card.mt.accentYellow

                Text {
                    id: zoneTxt
                    anchors.centerIn: parent
                    text: "ZONE : SAFE // NC-77"
                    color: card.mt.accentYellow
                    font.family: card.mt.monoFontFamily
                    font.pixelSize: 10
                    font.weight: Font.Black
                    font.letterSpacing: 1.0
                }
            }

            CyberStripe {
                x: 12
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 8
                width: 96
                height: 6
                mode: "diagonal"
                color: card.mt.accentFrame
                stripeWidth: 3
                gap: 6
            }
        }

        // Custom framed banner image
        FramedImage {
            id: bannerImg
            anchors.fill: parent
            source: card.bannerSource
            framing: card.bannerFraming
            decodeScale: 2
            visible: status === Image.Ready
        }

        // Subtle top gradient scrim for clock/net readability over bright banners
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 66
            visible: bannerImg.status === Image.Ready
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0.03, 0.04, 0.07, 0.72) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }

        // Clock & Date (top-left)
        Column {
            x: 12
            y: 10
            spacing: 2

            Text {
                text: card.clockText
                color: card.mt.accentCyan
                font.family: card.mt.monoFontFamily
                font.pixelSize: 22
                font.weight: Font.Black
            }

            Text {
                text: card.dateText.toUpperCase()
                color: card.mt.pInk
                font.family: card.mt.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 0.8
            }
        }

        // Live Net Speed (top-right)
        Column {
            anchors.right: parent.right
            anchors.rightMargin: 12
            y: 12
            spacing: 2

            Text {
                anchors.right: parent.right
                text: "↓ " + card.fmtRate(card.downloadBps)
                color: card.mt.accentYellow
                font.family: card.mt.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
            }

            Text {
                anchors.right: parent.right
                text: "↑ " + card.fmtRate(card.uploadBps)
                color: card.mt.accentMint
                font.family: card.mt.monoFontFamily
                font.pixelSize: 10
                font.weight: Font.Bold
            }
        }

        // Hover controls to change / frame / clear banner
        HoverHandler { id: bannerHover }

        Row {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 8
            spacing: 6
            visible: bannerHover.hovered

            CyberBox {
                width: 28; height: 24; cutTR: 5; cutBL: 5
                fillColor: Qt.rgba(0.04, 0.06, 0.1, 0.88)
                borderColor: card.mt.accentCyan; borderWidth: 1
                MaterialIcon { anchors.centerIn: parent; name: "image"; size: 14; color: card.mt.accentCyan }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: PanelImages.pick("banner", card.screenName)
                }
            }

            CyberBox {
                visible: bannerImg.status === Image.Ready
                width: 28; height: 24; cutTR: 5; cutBL: 5
                fillColor: Qt.rgba(0.04, 0.06, 0.1, 0.88)
                borderColor: card.mt.accentYellow; borderWidth: 1
                MaterialIcon { anchors.centerIn: parent; name: "crop"; size: 14; color: card.mt.accentYellow }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: PanelImages.frame("banner", false, card.screenName)
                }
            }

            CyberBox {
                visible: bannerImg.status === Image.Ready
                width: 28; height: 24; cutTR: 5; cutBL: 5
                fillColor: Qt.rgba(0.04, 0.06, 0.1, 0.88)
                borderColor: card.mt.accentFrame; borderWidth: 1
                MaterialIcon { anchors.centerIn: parent; name: "delete"; size: 14; color: card.mt.accentFrame }
                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: PanelImages.clear("banner")
                }
            }
        }
    }

    // ===== Avatar & User@Host =====
    Item {
        id: avatar
        x: 20
        y: 132
        width: 84
        height: 84

        Rectangle {
            anchors.fill: parent
            radius: 4
            color: card.mt.hudSurface
            border.width: 2
            border.color: card.mt.accentCyan
            antialiasing: true
        }

        MaterialIcon {
            anchors.centerIn: parent
            name: "account_circle"
            size: 32
            color: card.mt.accentCyan
            visible: avatarImg.status !== Image.Ready
        }

        FramedImage {
            id: avatarImg
            anchors.fill: parent
            anchors.margins: 3
            source: card.avatarSource
            framing: card.avatarFraming
            decodeScale: 2
            visible: status === Image.Ready
        }

        // Yellow tactical top-right bracket
        Rectangle { anchors.right: parent.right; anchors.top: parent.top; width: 12; height: 2; color: card.mt.accentYellow }
        Rectangle { anchors.right: parent.right; anchors.top: parent.top; width: 2; height: 12; color: card.mt.accentYellow }

        HoverHandler { id: avatarHover }

        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            radius: 3
            color: Qt.rgba(0.03, 0.05, 0.09, 0.78)
            visible: avatarHover.hovered

            Row {
                anchors.centerIn: parent
                spacing: 6

                MaterialIcon {
                    name: "edit"
                    size: 18
                    color: card.mt.accentCyan
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                        onClicked: PanelImages.pick("avatar", card.screenName)
                    }
                }
                MaterialIcon {
                    visible: avatarImg.status === Image.Ready
                    name: "crop"
                    size: 18
                    color: card.mt.accentYellow
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                        onClicked: PanelImages.frame("avatar", false, card.screenName)
                    }
                }
                MaterialIcon {
                    visible: avatarImg.status === Image.Ready
                    name: "close"
                    size: 18
                    color: card.mt.accentFrame
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor
                        onClicked: PanelImages.clear("avatar")
                    }
                }
            }
        }
    }

    Column {
        x: avatar.x + avatar.width + 14
        y: 176
        width: card.width - x - 14
        spacing: 3

        Text {
            width: parent.width
            text: card.userName.toUpperCase()
            color: card.mt.accentCyan
            font.family: card.mt.monoFontFamily
            font.pixelSize: 16
            font.weight: Font.Black
            font.letterSpacing: 1.0
            elide: Text.ElideRight
        }

        Text {
            width: parent.width
            text: "// @" + (card.hostName || "DECK").toUpperCase()
            color: card.mt.pInkSub
            font.family: card.mt.monoFontFamily
            font.pixelSize: 11
            font.weight: Font.Bold
            font.letterSpacing: 0.8
            elide: Text.ElideRight
        }
    }

    // Divider line above action row
    Rectangle {
        x: 16
        y: 234
        width: card.width - 32
        height: 1
        color: Qt.rgba(card.mt.accentCyan.r, card.mt.accentCyan.g, card.mt.accentCyan.b, 0.25)
    }

    // ===== Action Keys Row (Settings / Refresh / Edit) =====
    Row {
        id: utilRow
        x: 16
        y: 246
        spacing: 10

        Repeater {
            model: [
                { id: "settings", icon: "settings", label: "SETTINGS", active: false },
                { id: "refresh",  icon: "refresh",  label: "RELOAD",   active: false },
                { id: "edit",     icon: "stylus",   label: "EDIT",     active: card.editing }
            ]

            delegate: Item {
                id: actItem
                required property var modelData
                width: 96
                height: 44

                CyberBox {
                    anchors.fill: parent
                    cutTR: 9
                    cutBL: 7
                    fillColor: actItem.modelData.active
                        ? card.mt.accentCyan
                        : (actMa.containsMouse
                            ? Qt.rgba(card.mt.accentCyan.r, card.mt.accentCyan.g, card.mt.accentCyan.b, 0.18)
                            : Qt.rgba(1, 1, 1, 0.04))
                    borderColor: actItem.modelData.active
                        ? card.mt.accentYellow
                        : (actMa.containsMouse ? card.mt.accentCyan : card.mt.hudBorder)
                    borderWidth: 1.5
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 6

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: actItem.modelData.icon
                        size: 16
                        color: actItem.modelData.active ? "#050a10" : card.mt.accentCyan
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: actItem.modelData.label
                        color: actItem.modelData.active ? "#050a10" : card.mt.pInk
                        font.family: card.mt.monoFontFamily
                        font.pixelSize: 10
                        font.weight: Font.Black
                        font.letterSpacing: 0.7
                    }
                }

                MouseArea {
                    id: actMa
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (actItem.modelData.id === "settings")
                            card.settingsRequested()
                        else if (actItem.modelData.id === "refresh")
                            card.refreshRequested()
                        else if (actItem.modelData.id === "edit")
                            card.editToggled()
                    }
                }
            }
        }
    }

    // ===== Dedicated Cyberpunk Power / Session (+ shared Deck button when Dock is Decked) =====
    Row {
        id: bottomActionRow
        x: 16
        y: 300
        width: card.width - 32
        height: 46
        spacing: card.dockDecked ? 8 : 0

        Item {
            id: powerBtn
            width: card.dockDecked ? 174 : bottomActionRow.width
            height: 46

            CyberBox {
                anchors.fill: parent
                cutTR: 12
                cutBL: 10
                fillColor: card.powerOpen
                    ? card.mt.accentFrame
                    : (pwrMa.containsMouse
                        ? Qt.rgba(card.mt.accentFrame.r, card.mt.accentFrame.g, card.mt.accentFrame.b, 0.32)
                        : Qt.rgba(card.mt.accentFrame.r, card.mt.accentFrame.g, card.mt.accentFrame.b, 0.14))
                borderColor: card.powerOpen
                    ? card.mt.accentYellow
                    : (pwrMa.containsMouse ? card.mt.accentCyan : card.mt.accentFrame)
                borderWidth: card.powerOpen ? 2 : 1.5
            }

            // Left glowing LED accent bar
            Rectangle {
                x: 2
                y: 6
                width: 4
                height: parent.height - 16
                color: card.powerOpen ? card.mt.accentYellow : card.mt.accentCyan
            }

            Row {
                anchors.left: parent.left
                anchors.leftMargin: card.dockDecked ? 12 : 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: card.dockDecked ? 7 : 10

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "power_settings_new"
                    size: card.dockDecked ? 18 : 20
                    color: card.powerOpen ? card.mt.accentYellow : card.mt.accentCyan
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.dockDecked
                        ? (card.powerOpen ? "POWER [ON]" : "SESSION // POWER")
                        : (card.powerOpen ? "SESSION // POWER [ACTIVE]" : "SESSION // POWER CONTROLS")
                    color: card.powerOpen ? "#ffffff" : card.mt.pInk
                    font.family: card.mt.monoFontFamily
                    font.pixelSize: card.dockDecked ? 10 : 11
                    font.weight: Font.Black
                    font.letterSpacing: card.dockDecked ? 0.6 : 1.0
                }
            }

            MaterialIcon {
                visible: !card.dockDecked
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                name: card.powerOpen ? "expand_less" : "bolt"
                size: 18
                color: card.powerOpen ? card.mt.accentYellow : card.mt.accentCyan
            }

            MouseArea {
                id: pwrMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: card.powerToggled()
            }
        }

        // Decked Dock toggle button (shares the bottom row when dock.position === "decked")
        Item {
            id: deckBtn
            visible: card.dockDecked
            width: bottomActionRow.width - powerBtn.width - bottomActionRow.spacing
            height: 46

            CyberBox {
                anchors.fill: parent
                cutTR: 12
                cutBL: 10
                fillColor: card.dockOpen
                    ? card.mt.accentCyan
                    : (deckMa.containsMouse
                        ? Qt.rgba(card.mt.accentCyan.r, card.mt.accentCyan.g, card.mt.accentCyan.b, 0.28)
                        : Qt.rgba(card.mt.accentCyan.r, card.mt.accentCyan.g, card.mt.accentCyan.b, 0.12))
                borderColor: card.dockOpen
                    ? card.mt.accentYellow
                    : (deckMa.containsMouse ? card.mt.accentYellow : card.mt.accentCyan)
                borderWidth: card.dockOpen ? 2 : 1.5
            }

            Rectangle {
                x: 2
                y: 6
                width: 4
                height: parent.height - 16
                color: card.dockOpen ? card.mt.accentYellow : card.mt.accentMint
            }

            Row {
                anchors.centerIn: parent
                spacing: 6

                MaterialIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "dock_to_bottom"
                    size: 18
                    color: card.dockOpen ? "#050a10" : card.mt.accentCyan
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.dockOpen ? "DECK [ON]" : "DECK"
                    color: card.dockOpen ? "#050a10" : card.mt.pInk
                    font.family: card.mt.monoFontFamily
                    font.pixelSize: 10
                    font.weight: Font.Black
                    font.letterSpacing: 0.8
                }
            }

            MouseArea {
                id: deckMa
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: card.dockToggled()
            }
        }
    }
}
