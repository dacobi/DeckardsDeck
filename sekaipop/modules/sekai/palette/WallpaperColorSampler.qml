import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import "../../common/functions/PaletteMath.js" as PM

// Full-screen clean wallpaper eyedropper overlay for PaletteTool.
// Displays the active monitor's wallpaper unobstructed by app windows, caches its
// rendered PreserveAspectCrop pixels once in an offscreen Canvas ImageData buffer,
// and drives a 144 Hz cyberpunk magnifying loupe + live HEX readout on mouse move.
Item {
    id: root

    readonly property var mt: Theme.of(QsWindow.window)

    property bool active: false
    property string imageUrl: ""
    property int swatchIndex: 0
    property string initialHex: "#00f0ff"
    property real uiScale: 1.0

    signal colorPicked(string hex)
    signal cancelled()

    visible: root.active
    anchors.fill: parent

    property real cursorX: Math.round(root.width / 2)
    property real cursorY: Math.round(root.height / 2)
    property bool cursorMoved: false
    property string sampledHex: root.initialHex
    property int sampledR: 0
    property int sampledG: 240
    property int sampledB: 255
    property bool bufferReady: false
    property var _imgData: null
    property int _bufW: 0
    property int _bufH: 0
    property string _loadedUrl: ""

    function _resetAndLoad() {
        root.bufferReady = false
        root._imgData = null
        root.cursorMoved = false
        root.cursorX = Math.round(root.width / 2)
        root.cursorY = Math.round(root.height / 2)
        root.sampledHex = root.initialHex || "#00f0ff"
        if (!root.active || root.imageUrl === "")
            return
        if (root._loadedUrl !== "" && root._loadedUrl !== root.imageUrl) {
            pixelBuf.unloadImage(root._loadedUrl)
            root._loadedUrl = ""
        }
        if (pixelBuf.isImageLoaded(root.imageUrl)) {
            root._loadedUrl = root.imageUrl
            pixelBuf.requestPaint()
        } else {
            root._loadedUrl = root.imageUrl
            pixelBuf.loadImage(root.imageUrl)
        }
    }

    onActiveChanged: {
        if (root.active) {
            root._resetAndLoad()
        } else {
            root.bufferReady = false
            root._imgData = null
        }
    }

    onImageUrlChanged: {
        if (root.active)
            root._resetAndLoad()
    }

    onWidthChanged: {
        if (root.active && root._loadedUrl !== "" && pixelBuf.isImageLoaded(root._loadedUrl))
            pixelBuf.requestPaint()
    }
    onHeightChanged: {
        if (root.active && root._loadedUrl !== "" && pixelBuf.isImageLoaded(root._loadedUrl))
            pixelBuf.requestPaint()
    }

    function _sampleAt(mx, my) {
        const x = Math.max(0, Math.min(Math.max(0, root.width - 1), mx))
        const y = Math.max(0, Math.min(Math.max(0, root.height - 1), my))
        root.cursorX = x
        root.cursorY = y
        root.cursorMoved = true

        if (!root.bufferReady || !root._imgData || root._bufW <= 0 || root._bufH <= 0)
            return

        const px = Math.max(0, Math.min(root._bufW - 1, Math.floor(x)))
        const py = Math.max(0, Math.min(root._bufH - 1, Math.floor(y)))
        const off = (py * root._bufW + px) * 4
        const d = root._imgData
        const r = d[off]
        const g = d[off + 1]
        const b = d[off + 2]
        root.sampledR = r
        root.sampledG = g
        root.sampledB = b
        root.sampledHex = PM.fromRgb(r, g, b)
        loupeCanvas.requestPaint()
    }

    // Pixel-sampling backing Canvas (rendered once per activation at PreserveAspectCrop geometry).
    // Kept visible at opacity 0.001 underneath bgImg so Qt Quick reliably executes onPaint.
    Canvas {
        id: pixelBuf
        anchors.fill: parent
        visible: root.active
        opacity: 0.001
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate

        onImageLoaded: {
            if (root.active && root.imageUrl !== "" && pixelBuf.isImageLoaded(root.imageUrl))
                pixelBuf.requestPaint()
        }

        onPaint: {
            if (!root.active || root.imageUrl === "" || width <= 0 || height <= 0)
                return
            if (!pixelBuf.isImageLoaded(root.imageUrl))
                return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)

            const iw = bgImg.implicitWidth > 0 ? bgImg.implicitWidth : width
            const ih = bgImg.implicitHeight > 0 ? bgImg.implicitHeight : height
            const scale = Math.max(width / Math.max(1, iw), height / Math.max(1, ih))
            const drawW = iw * scale
            const drawH = ih * scale
            const drawX = (width - drawW) * 0.5
            const drawY = (height - drawH) * 0.5

            ctx.drawImage(root.imageUrl, drawX, drawY, drawW, drawH)
            try {
                const imgData = ctx.getImageData(0, 0, Math.round(width), Math.round(height))
                root._imgData = imgData.data
                root._bufW = imgData.width
                root._bufH = imgData.height
                root.bufferReady = true
                root._sampleAt(root.cursorX, root.cursorY)
            } catch (e) {
                root.bufferReady = false
                root._imgData = null
            }
        }
    }

    // Clean unobstructed wallpaper display (matches WallpaperLayer PreserveAspectCrop framing).
    Rectangle {
        anchors.fill: parent
        color: "#05070c"
    }

    Image {
        id: bgImg
        anchors.fill: parent
        source: root.active ? root.imageUrl : ""
        fillMode: Image.PreserveAspectCrop
        smooth: true
        asynchronous: false
        onStatusChanged: {
            if (status === Image.Ready && root.active && !root.bufferReady && pixelBuf.isImageLoaded(root.imageUrl))
                pixelBuf.requestPaint()
        }
    }

    // Subtle cyberpunk HUD top banner
    CyberBox {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(18 * root.uiScale)
        width: Math.round((bannerRow.implicitWidth + 28) * root.uiScale)
        height: Math.round(32 * root.uiScale)
        cutTR: Math.round(8 * root.uiScale)
        cutBL: Math.round(7 * root.uiScale)
        fillColor: Qt.rgba(0.03, 0.04, 0.08, 0.88)
        borderWidth: 1.5
        borderColor: root.mt.accentCyan

        Row {
            id: bannerRow
            anchors.centerIn: parent
            spacing: Math.round(8 * root.uiScale)

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: "colorize"
                size: Math.round(15 * root.uiScale)
                color: root.mt.accentCyan
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "WALLPAPER PIPETTE  //  SWATCH #" + (root.swatchIndex + 1)
                    + "   ·   CLICK TO PICK   ·   RIGHT-CLICK OR ESC TO CANCEL"
                color: root.mt.ink
                font.family: root.mt.monoFontFamily
                font.pixelSize: Math.max(9, Math.round(11 * root.uiScale))
                font.weight: Font.ExtraBold
                font.letterSpacing: 0.7
            }
        }
    }

    // Full-screen mouse capture (left-click picks, right-click cancels)
    MouseArea {
        id: samplerArea
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.BlankCursor

        onPositionChanged: mouse => root._sampleAt(mouse.x, mouse.y)
        onPressed: mouse => {
            if (mouse.button === Qt.RightButton) {
                root.cancelled()
                return
            }
            if (mouse.button === Qt.LeftButton) {
                root._sampleAt(mouse.x, mouse.y)
                if (root.sampledHex !== "")
                    root.colorPicked(root.sampledHex)
                else
                    root.cancelled()
            }
        }
    }

    // Precision crosshair directly at cursor coordinates
    Item {
        x: Math.round(root.cursorX)
        y: Math.round(root.cursorY)
        z: 10

        Rectangle {
            x: -11; y: -1; width: 8; height: 2
            color: "#000000"
            Rectangle { x: 1; y: 0.5; width: 6; height: 1; color: root.mt.accentCyan }
        }
        Rectangle {
            x: 3; y: -1; width: 8; height: 2
            color: "#000000"
            Rectangle { x: 1; y: 0.5; width: 6; height: 1; color: root.mt.accentCyan }
        }
        Rectangle {
            x: -1; y: -11; width: 2; height: 8
            color: "#000000"
            Rectangle { x: 0.5; y: 1; width: 1; height: 6; color: root.mt.accentCyan }
        }
        Rectangle {
            x: -1; y: 3; width: 2; height: 8
            color: "#000000"
            Rectangle { x: 0.5; y: 1; width: 1; height: 6; color: root.mt.accentCyan }
        }
    }

    // Cyberpunk magnifying loupe + live HEX/RGB readout (flips cleanly near screen edges)
    Item {
        id: loupeGroup
        z: 11

        readonly property int gridCells: 13
        readonly property int cellPx: Math.max(8, Math.round(10 * root.uiScale))
        readonly property int loupeSize: gridCells * cellPx
        readonly property int readoutH: Math.round(34 * root.uiScale)
        readonly property int totalW: loupeSize + 8
        readonly property int totalH: loupeSize + readoutH + 14
        readonly property int gap: Math.round(20 * root.uiScale)

        readonly property bool flipX: root.cursorX + gap + totalW + 12 > root.width
        readonly property bool flipY: root.cursorY + gap + totalH + 12 > root.height

        x: Math.round(flipX ? Math.max(8, root.cursorX - gap - totalW) : Math.min(root.width - totalW - 8, root.cursorX + gap))
        y: Math.round(flipY ? Math.max(8, root.cursorY - gap - totalH) : Math.min(root.height - totalH - 8, root.cursorY + gap))
        width: totalW
        height: totalH

        CyberBox {
            anchors.fill: parent
            cutTR: Math.round(10 * root.uiScale)
            cutBL: Math.round(9 * root.uiScale)
            fillColor: Qt.rgba(0.03, 0.04, 0.08, 0.94)
            borderWidth: 1.6
            borderColor: root.mt.accentCyan
        }

        // Zoomed 13x13 pixel neighborhood + highlighted center target cell
        Canvas {
            id: loupeCanvas
            x: 4
            y: 4
            width: loupeGroup.loupeSize
            height: loupeGroup.loupeSize
            renderStrategy: Canvas.Immediate

            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                const cells = loupeGroup.gridCells
                const half = Math.floor(cells / 2)
                const step = loupeGroup.cellPx
                const cx = Math.floor(root.cursorX)
                const cy = Math.floor(root.cursorY)

                if (root.bufferReady && root._imgData && root._bufW > 0 && root._bufH > 0) {
                    const d = root._imgData
                    const bw = root._bufW
                    const bh = root._bufH
                    for (let gy = 0; gy < cells; gy++) {
                        const sy = cy + (gy - half)
                        for (let gx = 0; gx < cells; gx++) {
                            const sx = cx + (gx - half)
                            if (sx >= 0 && sx < bw && sy >= 0 && sy < bh) {
                                const off = (sy * bw + sx) * 4
                                ctx.fillStyle = "rgb(" + d[off] + "," + d[off + 1] + "," + d[off + 2] + ")"
                            } else {
                                ctx.fillStyle = "#06080f"
                            }
                            ctx.fillRect(gx * step, gy * step, step, step)
                        }
                    }
                } else {
                    ctx.fillStyle = root.sampledHex
                    ctx.fillRect(0, 0, width, height)
                }

                // Subtle pixel grid lines
                ctx.strokeStyle = "rgba(0, 240, 255, 0.16)"
                ctx.lineWidth = 1
                for (let i = 1; i < cells; i++) {
                    const p = i * step + 0.5
                    ctx.beginPath()
                    ctx.moveTo(p, 0); ctx.lineTo(p, height)
                    ctx.moveTo(0, p); ctx.lineTo(width, p)
                    ctx.stroke()
                }

                // Highlighted center sampled pixel box
                const mid = half * step
                ctx.strokeStyle = "#000000"
                ctx.lineWidth = 3
                ctx.strokeRect(mid - 0.5, mid - 0.5, step + 1, step + 1)
                ctx.strokeStyle = "#00f0ff"
                ctx.lineWidth = 1.5
                ctx.strokeRect(mid + 0.5, mid + 0.5, step - 1, step - 1)
            }
        }

        // Live color swatch + HEX readout bar
        Row {
            x: 8
            y: loupeGroup.loupeSize + 10
            width: loupeGroup.width - 16
            height: loupeGroup.readoutH - 4
            spacing: 8

            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round(22 * root.uiScale)
                height: Math.round(22 * root.uiScale)
                radius: 2
                color: root.sampledHex
                border.width: 1.5
                border.color: root.mt.accentCyan
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 1

                Text {
                    text: root.sampledHex.toUpperCase()
                    color: root.mt.accentCyan
                    font.family: root.mt.monoFontFamily
                    font.pixelSize: Math.max(10, Math.round(12 * root.uiScale))
                    font.weight: Font.Black
                    font.letterSpacing: 0.8
                }

                Text {
                    text: root.sampledR + ", " + root.sampledG + ", " + root.sampledB
                    color: root.mt.inkSub
                    font.family: root.mt.monoFontFamily
                    font.pixelSize: Math.max(8, Math.round(9 * root.uiScale))
                    font.weight: Font.Bold
                }
            }
        }
    }
}
