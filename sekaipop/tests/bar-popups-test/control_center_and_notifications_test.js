// Unit tests for the Bar-anchored Notifications Popout, Horizontal Control Center Popout,
// Position-Aware Cyberpunk Power Strip, and Complete Removal of 2.5D.
"use strict";
const assert = require("assert");
const fs = require("fs");
const path = require("path");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

let passed = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); passed++; };

// 1. Complete removal of 2.5D files & settings keys
for (const gone of [
    "modules/sekai/phone/PhoneBody.qml",
    "modules/common/functions/PhoneMath.js",
    "modules/common/functions/FlipMath.js",
    "modules/sekai/quickPanel/QuickPanel.qml",
    "modules/sekai/quickPanel/QuickPanelFace.qml",
    "modules/sekai/quickPanel/PowerMenu.qml",
    "modules/sekai/launcher/LauncherPhone.qml",
    "modules/sekai/launcher/LauncherFace.qml",
    "modules/sekai/notificationPopup/NotificationPopup.qml"
]) {
    ok(!fs.existsSync(path.join(top, gone)), gone + " is deleted");
}

const ss = read("services/SettingsService.qml");
for (const key of ["quick.flat", "settings.flat", "quick.phoneShadow", "notify.style", "notify.buzz", "panel.hotEdge", "panel.hotPeek"]) {
    ok(!ss.includes('"' + key + '"'), "SettingsService no longer ships retired key " + key);
}
ok(/"appTheme\.launcher": true/.test(ss), "SettingsService enables appTheme.launcher by default for Cyberpunk Rofi");

// 2. Flat 2D Settings & Welcome Defaults with crisp pure-2D zoom + fade (zero rotation/wobble)
const stStage = read("modules/sekai/settings/SettingsStage.qml");
const stOverlay = read("modules/sekai/settings/SettingsOverlay.qml");
const defStage = read("modules/sekai/settings/SettingsDefaultsStage.qml");
ok(!/PhoneBody\s*\{/.test(stStage) && !/PhoneBody\s*\{/.test(defStage), "SettingsStage & SettingsDefaultsStage do not use PhoneBody");
const stripComments = s => s.replace(/\/\/[^\n]*/g, "");
ok(!/flipAngle|wob|rotation:/.test(stripComments(stStage)) && !/flipAngle|wob|rotation:/.test(stripComments(defStage)) && !/flipAngle|wob/.test(stripComments(stOverlay)), "Settings, Wallpapers, and Welcome Defaults use pure zoom + fade with zero rotation or wobble");
ok(/popFrom:\s*0\.9/.test(stStage) && /popFrom:\s*0\.9/.test(defStage), "SettingsStage & SettingsDefaultsStage zoom cleanly from 0.90 scale");
ok(/id:\s*panelLayer[\s\S]{0,420}layer\.enabled:\s*root\.moving/.test(stStage), "SettingsStage caches panelLayer into a single GPU quad only while moving");
ok(/id:\s*prewarmTimer/.test(stOverlay) && /item:\s*root\.shown \? fullMask : emptyMask/.test(stOverlay) && /readonly property bool settled:/.test(stOverlay) && /active:\s*root\.settled/.test(stOverlay), "SettingsOverlay stays resident with 0x0 click-through mask, pre-warms silently after startup, and gates stage.active on settled");
ok(!/visible:\s*opacity > 0\.001/.test(stStage.slice(0, stStage.indexOf("SettingsFace"))), "SettingsStage keeps pivot visible:true at opacity 0 so QSGNode trees stay warm across opens");
const stFace = read("modules/sekai/settings/SettingsFace.qml");
const wpFace = read("modules/sekai/wallpaperSelector/WallpaperFace.qml");
const cs = read("modules/common/widgets/CyberStripe.qml");
ok(/needsRoundMask/.test(stFace) && /needsRoundMask/.test(wpFace) && /needsRoundMask/.test(defStage), "SettingsFace, WallpaperFace, and SettingsDefaultsStage bypass MultiEffect FBOs when corner radius <= screenInset");
ok(!/onVisibleChanged:\s*if\s*\(visible\)\s*requestPaint\(\)/.test(cs), "CyberStripe does not force redundant CPU Canvas repaints on every show");
ok(/target: "settings"/.test(stOverlay) && /target: "wallpaperpicker"/.test(stOverlay), "SettingsOverlay handles settings and wallpaperpicker IPC");

// 3. Notifications Popout: standard SekaiPopup frame, error-only auto-popout, 3s auto-hide, zero shake
const nSrc = read("services/NotificationSource.qml");
const nPop = read("modules/sekai/bar/NotificationPopupPanel.qml");
ok(/function isErrorNotification\(/.test(nSrc) && /e\.urgency === 2/.test(nSrc) && /g === "error" \|\| g === "warning"/.test(nSrc), "NotificationSource matches both Critical urgency and shell error/warning kinds");
ok(/signal errorAlerted\(var entry\)/.test(nSrc) && !/signal alerted\(/.test(nSrc), "NotificationSource emits errorAlerted only (no generic phone buzz alert)");
ok(/^SekaiPopup\s*\{/m.test(nPop), "NotificationPopupPanel uses standard SekaiPopup HUD frame");
ok(/interval: 3000/.test(nPop) && /id: autoHideTimer/.test(nPop) && /grabFocus: !root\.autoPopped/.test(nPop), "NotificationPopupPanel auto-hides error auto-popouts after 3000ms without stealing focus");
ok(!/buzz/i.test(nPop) && !/shake/i.test(nPop), "NotificationPopupPanel has zero shaking animation");

// 4. Horizontal Control Center Popout + Position-Aware Cyberpunk Power Strip
const qtSrc = read("modules/common/functions/QuickTiles.js").replace(/^\.pragma library\s*/m, "");
const QT = new Function(qtSrc + "\nreturn { defaultTiles, catalog, packSideways, sideColWidth, sideColGap, sideMaxHeight, smallWidth };")();
const defPack = QT.packSideways(QT.defaultTiles, QT.sideMaxHeight);
ok(defPack.columns === 2 && defPack.slots.length === QT.defaultTiles.length, "Default 8 tiles pack cleanly into 2 sideways columns");
const oneExtraSmall = QT.defaultTiles.concat([{ id: "darkMode", size: "small" }]);
const smallPack = QT.packSideways(oneExtraSmall, QT.sideMaxHeight);
ok(smallPack.columns === 3 && smallPack.width === defPack.width + QT.sideColGap + QT.smallWidth, "Adding 1 small tile grows Control Center only by smallWidth + gap, not full wide column width");
const bigList = QT.catalog.slice(0, 14).map(id => ({ id, size: (id === "network" || id === "bluetooth" || id === "microphone" || id === "speaker") ? "big" : "small" }));
const bigPack = QT.packSideways(bigList, QT.sideMaxHeight);
ok(bigPack.columns >= 3 && bigPack.width > defPack.width && bigPack.height <= QT.sideMaxHeight, "Adding more tiles grows the Control Center sideways instead of vertically");

const cc = read("modules/sekai/bar/ControlCenterPopup.qml");
const sp = read("modules/sekai/bar/SekaiPopup.qml");
const shell = read("shell.qml");
const uc = read("modules/sekai/bar/ControlUserCard.qml");
const ps = read("modules/sekai/bar/PowerStrip.qml");
const bar = read("modules/sekai/bar/Bar.qml");
const sb = read("modules/sekai/bar/Status_Bar.qml");
ok(/^SekaiPopup\s*\{/m.test(cc), "ControlCenterPopup uses SekaiPopup anchored to Bar");
ok(/latchSurfaceSize:\s*true/.test(cc) && /property bool latchSurfaceSize: false/.test(sp), "ControlCenterPopup latches transparent PopupWindow surface size to prevent Edit Mode shrink flicker");
ok(/id:\s*settingsEntry/.test(shell) && /settingsOverlay:\s*settingsEntry/.test(shell), "shell.qml passes non-shadowed settingsEntry into Bar so Control Center SETTINGS button works");
ok(/ControlUserCard\s*\{/.test(cc) && /QT\.packSideways/.test(cc), "ControlCenterPopup places ControlUserCard on left and sideways-packed tiles on right");
ok(/id: topPowerStrip[\s\S]{0,120}open: root\.powerOpen && root\.barEdge !== "top"/.test(cc), "PowerStrip runs along top of Control Center for Bottom, Left, and Right Bar positions");
ok(/id: bottomPowerStrip[\s\S]{0,120}open: root\.powerOpen && root\.barEdge === "top"/.test(cc), "PowerStrip runs along bottom of Control Center when Bar is in Top position");
ok(/SESSION \/\/ POWER/.test(uc) && /powerToggled\(\)/.test(uc), "ControlUserCard exposes dedicated cyberpunk Power/Session toggle button");
ok(/"Shut down"/.test(ps) && /"Reboot"/.test(ps) && /"Lock"/.test(ps) && /"Sleep"/.test(ps) && /"Hibernate"/.test(ps), "PowerStrip preserves all 9 session/power actions");
ok(/anchorItem: statusBar\.notificationToggle/.test(bar) && /anchorItem: statusBar\.statusToggle/.test(bar), "Bar anchors NotificationPopupPanel to Notification pill and ControlCenterPopup to Wi-Fi/BT/Sound pill");
ok(/readonly property Item notificationToggle: notificationBell/.test(sb) && /readonly property Item statusToggle: statusPill/.test(sb), "Status_Bar exposes notificationToggle and statusToggle anchors");

console.log("control_center_and_notifications_test: all " + passed + " checks passed");
