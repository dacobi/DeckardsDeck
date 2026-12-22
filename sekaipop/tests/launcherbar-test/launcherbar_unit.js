// Unit tests for the redesigned multi-instance "Launcher" widget
// (LauncherBarMath.js, LauncherBarService.qml, AppDragService.qml, LauncherBar.qml,
// LauncherAnchorMenu.qml, Dock.qml handoff & ownership, EditMode, shell, presets, settings).
"use strict";
const assert = require("assert");
const fs = require("fs");
const path = require("path");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

const mathSrc = read("modules/common/functions/LauncherBarMath.js");
const svcSrc = read("services/LauncherBarService.qml");
const dragSrc = read("services/AppDragService.qml");
const barSrc = read("modules/sekai/launcherBar/LauncherBar.qml");
const menuSrc = read("modules/sekai/launcherBar/LauncherAnchorMenu.qml");
const ghostSrc = read("modules/sekai/launcherBar/AppDragGhost.qml");
const dockSrc = read("modules/sekai/dock/Dock.qml");
const qpSrc = read("modules/sekai/quickPanel/QuickPanel.qml");
const faceSrc = read("modules/sekai/launcher/LauncherFace.qml");
const rowSrc = read("modules/sekai/launcher/AppResultRow.qml");
const pageSrc = read("modules/sekai/settings/SettingsPageDesktop.qml");
const shellSrc = read("shell.qml");
const editSrc = read("services/EditMode.qml");
const traySrc = read("modules/sekai/editMode/EditTray.qml");
const slotSrc = read("modules/sekai/editMode/EditTraySlot.qml");
const editGhostSrc = read("modules/sekai/editMode/EditDragGhost.qml");
const thumbSrc = read("modules/sekai/editMode/EdgeBarThumb.qml");
const presetSrc = read("services/PresetWidgets.qml");

// 1. LauncherBarMath pure helpers
ok(/^\.pragma library/.test(mathSrc), "LauncherBarMath is a QML JS library");
for (const fn of ["anchorThickness", "defaultOrientation", "isEdgeVertical", "isAnchorAtEnd", "checkCornerTurn", "shouldBreakLoose", "clipSnapPlacement", "clipSnappedOrigin", "detectClipSnap", "shouldDetachFromClip", "normalize", "migrateState", "nearestEdge", "clampEdgeOffset", "matchesApp"]) {
    ok(new RegExp("function\\s+" + fn + "\\s*\\(").test(mathSrc), "LauncherBarMath defines " + fn + "()");
}

// 2. LauncherBarService multi-instance methods & running-app ownership
ok(/^pragma Singleton/.test(svcSrc), "LauncherBarService is a singleton");
for (const fn of [
    "setShown", "ensureOne", "addLauncher", "removeLauncher", "updateLauncher",
    "hasAttachedLauncher", "clipInheritPatch", "snapToClip", "detachFromClip", "syncAttachedLaunchers",
    "addApp", "removeAppAt", "removeApp", "moveApp", "clearApps", "launch",
    "claimLaunch", "ownerLauncherForClass", "ownsRunningClass", "matchesWindowClass",
    "addDrop", "snapshot", "restore", "persist"
]) {
    ok(new RegExp("function\\s+" + fn + "\\s*\\(").test(svcSrc), "LauncherBarService defines " + fn + "()");
}
ok(/property var items:/.test(svcSrc) && /property var ids:/.test(svcSrc), "LauncherBarService stores multi-instance items & ids");
ok(/LBM\.defaultOrientation\(patch\.position\)/.test(svcSrc), "LauncherBarService auto-matches orientation on position change");

// 3. AppDragService multi-target & Dock handoff support
ok(/^pragma Singleton/.test(dragSrc), "AppDragService is a singleton");
ok(/property string targetLauncherId:/.test(dragSrc), "AppDragService tracks targetLauncherId");
ok(/property bool overLocked:/.test(dragSrc), "AppDragService tracks overLocked");
for (const fn of ["registerTarget", "unregisterTarget", "toScreenPoint", "startDrag", "updateDrag", "endDrag", "cancelDrag"]) {
    ok(new RegExp("function\\s+" + fn + "\\s*\\(").test(dragSrc), "AppDragService defines " + fn + "()");
}

// 4. LauncherBar UI features: 1/3 Anchor Strip, hover-delayed '+', drag-to-'X', running dots, Dock-parity hiding, EditChrome + resize
ok(/LBM\.anchorThickness\(launcherWin\.pillThickness\)/.test(barSrc), "LauncherBar sizes Anchor Strip to 1/3 bar thickness");
ok(/id:\s*anchorStrip/.test(barSrc) && /LauncherAnchorMenu/.test(barSrc), "LauncherBar renders cyberpunk Anchor Strip with right-click settings popup");
ok(/id:\s*addRevealTimer/.test(barSrc) && /interval:\s*launcherWin\.addHoverDelayMs/.test(barSrc), "LauncherBar hides '+' until Anchor Strip hovered for configurable delay");
ok(/id:\s*removeRevealTimer/.test(barSrc) && /dragRemoveReady/.test(barSrc), "LauncherBar delays 'X' removal reveal by addHoverDelayMs");
ok(/rotation:\s*launcherWin\.vertical \? 0 : 90/.test(barSrc), "LauncherBar rotates CyberStripe 90deg in horizontal mode");
ok(/HoverHandler\s*\{\s*id:\s*anchorHover/.test(barSrc) && /HoverHandler\s*\{\s*id:\s*actionHover/.test(barSrc), "LauncherBar uses HoverHandler for anchor and action hover so BarTip never steals hover");
ok(/function\s+axisCoord\(/.test(barSrc) && /function\s+distFromAnchor\(/.test(barSrc) && /LBM\.isAnchorAtEnd\(/.test(barSrc), "LauncherBar supports perpendicular orientation and far-end Anchor Strip positioning");
ok(/openAppsForLauncher\(/.test(barSrc) && /openAppsForLauncher\(/.test(qpSrc) && /pickingLauncherId/.test(svcSrc), "Clicking '+' opens Cyberdeck Apps in single-pick mode for that Launcher");
ok(/pickingForLauncher/.test(faceSrc), "LauncherFace indicates Launcher add-pick mode");
ok(/actionSlotIsRemove \? "close" : "add"/.test(barSrc), "LauncherBar transforms '+' into 'X' removal field on drag to Anchor Strip");
ok(/actionStartOffset:\s*launcherWin\.actionSlotIsRemove[\s\S]{0,220}appBlockLength \+ launcherWin\.iconGap/.test(barSrc), "LauncherBar places '+' at the far end of the icon list while keeping 'X' beside the Anchor Strip");
ok(/!launcherWin\.locked/.test(barSrc) && /LauncherBarService\.removeAppAt\(launcherWin\.launcherId, from\)/.test(barSrc), "LauncherBar respects lock and removes via drag-to-X");
ok(/DockRunDot/.test(barSrc) && /runningInfoForApp/.test(barSrc) && /LauncherBarService\.ownerLauncherForClass/.test(barSrc), "LauncherBar displays running-app indicators & controls for owned apps");
ok(/DockService\.hold\(/.test(barSrc) && /DockService\.covers\(/.test(barSrc), "LauncherBar supports Dock-parity Smart Hide");
ok(/EditChrome \{/.test(barSrc) && /id:\s*resizeHandle/.test(barSrc) && /id:\s*alignToolbar/.test(barSrc), "LauncherBar integrates EditChrome, resize handle, and edge alignment in Edit Desktop");
ok(!/EditPreview\s*\{/.test(barSrc), "LauncherBar does not use competing per-instance EditPreview grabs");
ok(/LBM\.checkCornerTurn\(/.test(barSrc) && /id:\s*cornerSnapCooldown/.test(barSrc), "LauncherBar supports corner-turn edge snapping in Edit Desktop");
ok(/id:\s*autoShrinkTimer/.test(barSrc) && /id:\s*shrinkExpandTimer/.test(barSrc) && /launcherWin\.setCollapsed\(/.test(barSrc), "LauncherBar supports locked click-to-shrink and auto-shrink timers");
ok(/AppDragService\.registerTarget\(launcherWin\)/.test(barSrc), "LauncherBar registers with AppDragService");
ok(/id:\s*clipSnapGhost/.test(barSrc) && /LBM\.detectClipSnap\(/.test(barSrc) && /LBM\.clipSnappedOrigin\(/.test(barSrc), "LauncherBar renders Clip snap preview ghost and snaps to Clip free edge");
ok(/id:\s*barGlassBody/.test(barSrc) && /hud-dot-tile\.png/.test(barSrc), "LauncherBar renders cyberpunk transparent dotted smoked glass in Bar mode");
ok(/Detach from Clip/.test(menuSrc) && /detachClipRequested/.test(menuSrc), "LauncherAnchorMenu exposes Detach from Clip when snapped");
ok(/LBM\.detectClipSnap\(/.test(editSrc) && /LauncherBarService\.snapToClip\(/.test(editSrc), "EditMode supports snapping newly dropped Launchers onto Clip");

// 5. LauncherAnchorMenu controls
ok(/Lock Launcher/.test(menuSrc) && /Auto-shrink/.test(menuSrc) && /Hover to open/.test(menuSrc) && /Stay visible/.test(menuSrc) && /Orientation/.test(menuSrc) && /Growth direction/.test(menuSrc) && /Always on top/.test(menuSrc) && /Smart/.test(menuSrc) && /\+ Hover delay/.test(menuSrc) && /Delete Launcher/.test(menuSrc), "LauncherAnchorMenu exposes Lock, Auto-shrink, Hover-to-open, Stay visible, Alignment, Orientation, Growth direction, Hiding, Always on Top, Hover Delay, and Delete");

// 6. Dock integration (suppresses Launcher-owned open apps & drags open apps to Launcher)
ok(/!LauncherBarService\.ownsRunningClass\(cls\)/.test(dockSrc), "Dock suppresses unpinned open-app icons owned by a Launcher");
ok(/onOwnershipRevChanged/.test(dockSrc), "Dock refreshes autoSlots when Launcher ownership changes");
ok(/AppDragService\.startDrag\(/.test(dockSrc) && /AppDragService\.endDrag\(\)/.test(dockSrc), "Dock hands off outward app drags to AppDragService");

// 7. LauncherFace & AppResultRow still initiate AppDragService drags
ok(/AppDragService\.startDrag\(/.test(faceSrc) && /AppDragService\.endDrag\(\)/.test(faceSrc), "LauncherFace grid tiles support dragging to Launcher");
ok(/AppDragService\.startDrag\(/.test(rowSrc) && /AppDragService\.endDrag\(\)/.test(rowSrc), "AppResultRow search rows support dragging to Launcher");

// 8. EditMode, PresetWidgets, Settings, and shell.qml multi-instance wiring
ok(/title: "Launcher"/.test(pageSrc) && /Add new Launcher/.test(pageSrc), "SettingsPageDesktop has multi-instance Launcher controls");
ok(/\{ id: "launcherbar", title: "Launcher", icon: "apps", thumb: "edgebar" \}/.test(editSrc), "EditMode.widgetList includes Launcher with static edgebar thumb");
ok(/EdgeBarThumb/.test(slotSrc) && /EdgeBarThumb/.test(editGhostSrc) && /thumb: modelData\.thumb/.test(traySrc) && /CyberStripe/.test(thumbSrc), "Edit Desktop shelf & drag ghost render static EdgeBarThumb preview");
ok(/id\.indexOf\("launcherbar:"\) === 0/.test(editSrc) && /LBM\.nearestEdge\(/.test(editSrc), "EditMode handles multi-instance launcherbar:<id> and nearest-edge drop");
ok(/id: "launcherbar", service: LauncherBarService, skip: \["apps", "items"\]/.test(presetSrc), "PresetWidgets registers launcherbar with skip: ['apps', 'items']");
ok(/LauncherBarService\.slots/.test(shellSrc) && /LauncherBar \{/.test(shellSrc) && /AppDragGhost \{\}/.test(shellSrc), "shell.qml spawns multi-instance LauncherBar Variants over live monitor-matched LauncherBarService.slots");
ok(/function isScreenConnected\(/.test(svcSrc) && /!root\.isScreenConnected\(r\.screen\)/.test(svcSrc), "LauncherBarService skips Clip sync for disconnected monitors during DPMS wake");
ok(/launcherWin\.modelData\.screen/.test(barSrc), "LauncherBar binds PanelWindow.screen directly from its Variants modelData slot");
ok(/function liveAxisCoord\(/.test(barSrc) && /liveBaseY/.test(barSrc) && /id:\s*trayViewport/.test(barSrc) && /clip:\s*launcherWin\.sizeAnimating/.test(barSrc),
    "LauncherBar anchors far-edge/bottom unshrink smoothly to live pillBox size and clips emerging icons to trayViewport during animation");
ok(/actionSlotVisible:\s*!launcherWin\.iconsHidden/.test(barSrc) && /launcherWin\.addRevealed = false/.test(barSrc),
    "LauncherBar hides '+' immediately on Anchor Strip collapse alongside normal icons");
ok(/Echoes Of XMMS/.test(barSrc) && /isWindowBoundToApp\(/.test(barSrc) && /ownsWindowAddress\(/.test(svcSrc) && /learnedClassMap/.test(svcSrc) && /windowClaims/.test(svcSrc),
    "LauncherBarService and LauncherBar track EOX and dynamic window-launch correlation for Wine/Flatpak apps");
ok(/WlrLayershell\.namespace: "sekaipop-app-drag-ghost"/.test(ghostSrc), "AppDragGhost uses overlay layer namespace");

console.log("launcherbar_unit: all " + n + " checks passed");
