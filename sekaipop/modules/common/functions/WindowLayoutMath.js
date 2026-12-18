.pragma library

// Pure JS helpers for reconstructing Hyprland dwindle (BSP) tiled layouts
// and exact floating window positions on bulk Hide All / Show All
// (DockService.qml & WorkspaceClip.qml), kept free of QML/Quickshell so
// unit tests can run directly under Node.

function hexAddr(address) {
    var a = String(address === undefined || address === null ? "" : address).trim()
    if (a === "")
        return ""
    return a.indexOf("0x") === 0 ? a : ("0x" + a)
}

function bareAddr(address) {
    var a = String(address === undefined || address === null ? "" : address).trim()
    return a.indexOf("0x") === 0 ? a.slice(2) : a
}

function clamp(v, lo, hi) {
    v = Number(v)
    if (!isFinite(v))
        v = lo
    return Math.max(lo, Math.min(hi, v))
}

function num(v, fallback) {
    v = Number(v)
    return isFinite(v) ? v : fallback
}

// Reconstruct a binary space partition (Hyprland dwindle split tree) from an
// array of tiled window snapshots:
//   [{ address, at: [x, y], size: [w, h], ... }, ...]
// Returns either:
//   { type: "leaf", client }
//   { type: "split", axis: "vertical" | "horizontal", ratio: Number, first: Node, second: Node }
//   or null if `clients` is empty.
function buildBspTree(clients) {
    if (!Array.isArray(clients) || clients.length === 0)
        return null
    if (clients.length === 1)
        return { type: "leaf", client: clients[0] }

    var TOL = 4
    var minX = Infinity
    var maxX = -Infinity
    var minY = Infinity
    var maxY = -Infinity

    for (var i = 0; i < clients.length; i++) {
        var c = clients[i]
        var x = num(c.at && c.at[0], 0)
        var y = num(c.at && c.at[1], 0)
        var w = Math.max(1, num(c.size && c.size[0], 1))
        var h = Math.max(1, num(c.size && c.size[1], 1))
        if (x < minX) minX = x
        if (x + w > maxX) maxX = x + w
        if (y < minY) minY = y
        if (y + h > maxY) maxY = y + h
    }

    var bestCut = null

    function considerCut(axis, first, second, firstMax, secondMin, minBound, maxBound) {
        var mid = (firstMax + secondMin) / 2.0
        var span = Math.max(1, maxBound - minBound)
        var frac = clamp((mid - minBound) / span, 0.05, 0.95)
        var ratio = clamp(frac * 2.0, 0.1, 1.9)
        var balanceErr = Math.abs(frac - 0.5)
        if (!bestCut || balanceErr < bestCut.balanceErr - 1e-4) {
            bestCut = {
                axis: axis,
                ratio: ratio,
                balanceErr: balanceErr,
                first: first,
                second: second
            }
        }
    }

    // Candidate vertical cuts (left | right -> preselect r)
    var xSeen = {}
    var xEdges = []
    for (var xi = 0; xi < clients.length; xi++) {
        var xe = num(clients[xi].at && clients[xi].at[0], 0) + Math.max(1, num(clients[xi].size && clients[xi].size[0], 1))
        if (!xSeen[xe]) {
            xSeen[xe] = true
            xEdges.push(xe)
        }
    }
    xEdges.sort(function(a, b) { return a - b })

    for (var xk = 0; xk < xEdges.length; xk++) {
        var xCut = xEdges[xk]
        var left = []
        var right = []
        var leftMax = -Infinity
        var rightMin = Infinity
        for (var j = 0; j < clients.length; j++) {
            var cj = clients[j]
            var cx = num(cj.at && cj.at[0], 0)
            var cw = Math.max(1, num(cj.size && cj.size[0], 1))
            if (cx + cw <= xCut + TOL) {
                left.push(cj)
                if (cx + cw > leftMax) leftMax = cx + cw
            } else if (cx >= xCut - TOL) {
                right.push(cj)
                if (cx < rightMin) rightMin = cx
            }
        }
        if (left.length > 0 && right.length > 0 && (left.length + right.length) === clients.length)
            considerCut("vertical", left, right, leftMax, rightMin, minX, maxX)
    }

    // Candidate horizontal cuts (top / bottom -> preselect d)
    var ySeen = {}
    var yEdges = []
    for (var yi = 0; yi < clients.length; yi++) {
        var ye = num(clients[yi].at && clients[yi].at[1], 0) + Math.max(1, num(clients[yi].size && clients[yi].size[1], 1))
        if (!ySeen[ye]) {
            ySeen[ye] = true
            yEdges.push(ye)
        }
    }
    yEdges.sort(function(a, b) { return a - b })

    for (var yk = 0; yk < yEdges.length; yk++) {
        var yCut = yEdges[yk]
        var top = []
        var bottom = []
        var topMax = -Infinity
        var bottomMin = Infinity
        for (var m = 0; m < clients.length; m++) {
            var cm = clients[m]
            var cy = num(cm.at && cm.at[1], 0)
            var ch = Math.max(1, num(cm.size && cm.size[1], 1))
            if (cy + ch <= yCut + TOL) {
                top.push(cm)
                if (cy + ch > topMax) topMax = cy + ch
            } else if (cy >= yCut - TOL) {
                bottom.push(cm)
                if (cy < bottomMin) bottomMin = cy
            }
        }
        if (top.length > 0 && bottom.length > 0 && (top.length + bottom.length) === clients.length)
            considerCut("horizontal", top, bottom, topMax, bottomMin, minY, maxY)
    }

    if (bestCut) {
        var fNode = buildBspTree(bestCut.first)
        var sNode = buildBspTree(bestCut.second)
        if (fNode && sNode) {
            return {
                type: "split",
                axis: bestCut.axis,
                ratio: bestCut.ratio,
                first: fNode,
                second: sNode
            }
        }
    }

    // Fallback when windows overlap or lack a clean guillotine cut:
    // sort top-to-bottom, left-to-right and chain splits.
    var sorted = clients.slice().sort(function(a, b) {
        var ay = num(a.at && a.at[1], 0)
        var by = num(b.at && b.at[1], 0)
        if (ay !== by) return ay - by
        return num(a.at && a.at[0], 0) - num(b.at && b.at[0], 0)
    })
    var firstLeafNode = { type: "leaf", client: sorted[0] }
    var secondTree = buildBspTree(sorted.slice(1))
    var y0 = num(sorted[0].at && sorted[0].at[1], 0)
    var h0 = Math.max(1, num(sorted[0].size && sorted[0].size[1], 1))
    var y1 = num(sorted[1].at && sorted[1].at[1], 0)
    var fallbackAxis = (y1 > y0 + h0 / 2) ? "horizontal" : "vertical"
    return {
        type: "split",
        axis: fallbackAxis,
        ratio: 1.0,
        first: firstLeafNode,
        second: secondTree
    }
}

function firstLeaf(node) {
    if (!node)
        return null
    if (node.type === "leaf")
        return node.client
    return firstLeaf(node.first)
}

// Build atomic Hyprland command batches (`{ lua: [...], classic: [...] }`) to
// restore minimized windows back onto `wsId` in their exact prior layout:
//   - `tiledWithLayout`: tiled windows with saved `{ address, at, size, fullscreen }`
//   - `extraTiled`:      tiled windows without saved geometry (e.g. individually minimized earlier)
//   - `floatingWins`:    floating windows (`{ address, at?, size?, fullscreen? }`)
//   - `focusAddress`:    optional address of the previously focused window
function buildRestoreBatch(wsId, tiledWithLayout, extraTiled, floatingWins, focusAddress) {
    var lua = []
    var classic = []
    var ws = Math.round(num(wsId, 1))
    var fullscreenTargets = []

    function pushMoveWs(addr) {
        var h = hexAddr(addr)
        if (h === "")
            return
        lua.push("hl.dsp.window.move({ workspace = " + ws + ", follow = false, window = \"address:" + h + "\" })")
        classic.push("movetoworkspacesilent " + ws + ",address:" + h)
    }

    function pushFocus(addr) {
        var h = hexAddr(addr)
        if (h === "")
            return
        lua.push("hl.dsp.focus({ window = \"address:" + h + "\" })")
        classic.push("focuswindow address:" + h)
    }

    function pushLayout(msg) {
        lua.push("hl.dsp.layout(\"" + msg + "\")")
        classic.push("layoutmsg " + msg)
    }

    function pushFloatingGeom(win) {
        var h = hexAddr(win.address)
        if (h === "")
            return
        if (win.size && win.size.length >= 2) {
            var w = Math.max(20, Math.round(num(win.size[0], 0)))
            var ht = Math.max(20, Math.round(num(win.size[1], 0)))
            if (w > 20 && ht > 20) {
                lua.push("hl.dsp.window.resize({ x = " + w + ", y = " + ht + ", relative = false, window = \"address:" + h + "\" })")
                classic.push("resizewindowpixel exact " + w + " " + ht + ",address:" + h)
            }
        }
        if (win.at && win.at.length >= 2) {
            var x = Math.round(num(win.at[0], 0))
            var y = Math.round(num(win.at[1], 0))
            lua.push("hl.dsp.window.move({ x = " + x + ", y = " + y + ", relative = false, window = \"address:" + h + "\" })")
            classic.push("movewindowpixel exact " + x + " " + y + ",address:" + h)
        }
    }

    function recordFullscreen(win) {
        var fs = Math.round(num(win && win.fullscreen, 0))
        if (fs === 1 || fs === 2)
            fullscreenTargets.push({ address: hexAddr(win.address), mode: fs })
    }

    function expandNode(node, firstAnchorAddr) {
        if (!node || node.type !== "split")
            return
        var secondClient = firstLeaf(node.second)
        if (!secondClient)
            return
        var secondAddr = hexAddr(secondClient.address)
        var dir = node.axis === "vertical" ? "r" : "d"
        if (firstAnchorAddr !== "") {
            pushFocus(firstAnchorAddr)
            pushLayout("preselect " + dir)
        }
        pushMoveWs(secondAddr)
        recordFullscreen(secondClient)

        // Apply non-default split ratio while this split node is still the
        // immediate parent of `firstAnchorAddr` (before subdividing `first`).
        if (firstAnchorAddr !== "" && Math.abs(num(node.ratio, 1.0) - 1.0) > 0.05) {
            pushFocus(firstAnchorAddr)
            pushLayout("splitratio " + num(node.ratio, 1.0).toFixed(2) + " exact")
        }

        expandNode(node.first, firstAnchorAddr)
        expandNode(node.second, secondAddr)
    }

    // 1. Restore tiled windows in exact BSP dwindle split order
    var tiled = Array.isArray(tiledWithLayout) ? tiledWithLayout : []
    var tree = buildBspTree(tiled)
    if (tree) {
        var rootClient = firstLeaf(tree)
        if (rootClient) {
            var rootAddr = hexAddr(rootClient.address)
            pushMoveWs(rootAddr)
            recordFullscreen(rootClient)
            expandNode(tree, rootAddr)
        }
    }

    // 2. Restore any extra tiled windows without saved layout rects
    var extras = Array.isArray(extraTiled) ? extraTiled : []
    for (var ei = 0; ei < extras.length; ei++) {
        var ex = extras[ei]
        if (!ex || !ex.address)
            continue
        pushMoveWs(ex.address)
        recordFullscreen(ex)
    }

    // 3. Restore floating windows + exact prior size/position
    var floats = Array.isArray(floatingWins) ? floatingWins : []
    for (var fi = 0; fi < floats.length; fi++) {
        var fl = floats[fi]
        if (!fl || !fl.address)
            continue
        pushMoveWs(fl.address)
        pushFloatingGeom(fl)
        recordFullscreen(fl)
    }

    // 4. Re-apply maximized / fullscreen state
    for (var si = 0; si < fullscreenTargets.length; si++) {
        var ft = fullscreenTargets[si]
        if (!ft.address)
            continue
        pushFocus(ft.address)
        var modeName = ft.mode === 1 ? "maximized" : "fullscreen"
        lua.push("hl.dsp.window.fullscreen({ mode = \"" + modeName + "\", action = \"toggle\" })")
        classic.push("fullscreen " + ft.mode)
    }

    // 5. Restore previous keyboard focus
    var focusHex = hexAddr(focusAddress)
    if (focusHex !== "")
        pushFocus(focusHex)

    return { lua: lua, classic: classic }
}
