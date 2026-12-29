// Unit tests for the Center Bar Action Pills (Power, Settings, Dock),
// 2D Edge+Alignment Dock Positioning, Coherent Screen-Edge HUD Notch Rotation,
// and Special-Case Decked Dock (pinned-only DockStrip + shared Power/Deck controls).
"use strict";
const assert = require("assert");
const fs = require("fs");
const path = require("path");

const top = path.join(__dirname, "..", "..");
const read = rel => fs.readFileSync(path.join(top, rel), "utf8");

let passed = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); passed++; };

const ss = read("services/SettingsService.qml");
const bls = read("services/BarLayoutService.qml");
const spb = read("modules/sekai/settings/SettingsPageBar.qml");
const spd = read("modules/sekai/settings/SettingsPageDesktop.qml");
const bap = read("modules/sekai/bar/BarActionPill.qml");
const sb = read("modules/sekai/bar/Status_Bar.qml");
const bar = read("modules/sekai/bar/Bar.qml");
const cc = read("modules/sekai/bar/ControlCenterPopup.qml");
const uc = read("modules/sekai/bar/ControlUserCard.qml");
const ds = read("modules/sekai/bar/DockStrip.qml");
const msa = read("modules/sekai/dock/MediaSlotAdapter.qml");
const msb = read("modules/sekai/dock/MediaSlotBadge.qml");
const clip = read("modules/sekai/clip/WorkspaceClip.qml");
const lbar = read("modules/sekai/launcherBar/LauncherBar.qml");
const dock = read("modules/sekai/dock/Dock.qml");
const dockSvc = read("services/DockService.qml");
const pill = read("modules/common/widgets/Pill.qml");
const sg = read("modules/sekai/quickPanel/ScreenGlyph.qml");
const epk = read("modules/sekai/editMode/EditPickKey.qml");
const edb = read("modules/sekai/editMode/EditDockBoard.qml");
const sChoice = read("modules/sekai/settings/SettingChoice.qml");
const sChip = read("modules/sekai/settings/SettingChip.qml");
const shell = read("shell.qml");

// 1. Center Bar Action Pills (Power, Settings, Dock) — defaults ON, layout, settings, wiring
ok(/"bar\.power": true/.test(ss), "SettingsService enables bar.power by default");
ok(/"bar\.settings": true/.test(ss), "SettingsService enables bar.settings by default");
ok(/"bar\.dock": true/.test(ss), "SettingsService enables bar.dock by default");
ok(/power:\s*root\.flag\("bar\.power"\)/.test(ss) && /settings:\s*root\.flag\("bar\.settings"\)/.test(ss) && /dock:\s*root\.flag\("bar\.dock"\)/.test(ss), "SettingsService exposes power, settings, dock in barModules");

ok(/id: "power"[\s\S]{0,60}power_settings_new/.test(bls), "BarLayoutService defines builtin power module");
ok(/id: "settings"[\s\S]{0,60}settings/.test(bls), "BarLayoutService defines builtin settings module");
ok(/id: "dock"[\s\S]{0,60}dock_to_bottom/.test(bls), "BarLayoutService defines builtin dock module");
ok(/center:\s*\[[^\]]*"power"[^\]]*"settings"[^\]]*"dock"[^\]]*\]/.test(bls), "BarLayoutService places power, settings, dock in defaults.center");

ok(/key:\s*"bar\.power"/.test(spb) && /key:\s*"bar\.settings"/.test(spb) && /key:\s*"bar\.dock"/.test(spb), "SettingsPageBar exposes switches for bar.power, bar.settings, bar.dock");

ok(/property bool dangerTint: false/.test(bap) && /signal clicked\(\)/.test(bap) && /BarTip\s*\{/.test(bap) && /HoverHandler\s*\{/.test(bap), "BarActionPill implements compact Bar pill with HoverHandler recovery, active/danger tint, and hover BarTip");
const bt = read("modules/sekai/bar/BarTip.qml");
const ph = read("services/PopupHandoff.qml");
ok(/root\.barPosition !== "top"/.test(bt) && /root\.barPosition !== "left"/.test(bt), "BarTip does not shift Top/Left Bar window coordinates by BarPositionService.reserved");
ok(/id:\s*lingerTimer[\s\S]{0,60}interval:\s*350/.test(bt) && /effectiveShown/.test(bt), "BarTip lingers 350ms on leave and recovers Bar hover via HoverHandler");
ok(/function claimTip\(/.test(ph) && /PopupHandoff\.claimTip\(root\)/.test(bt) && /enabled:\s*!root\.snapOut/.test(bt), "BarTip snaps away immediately (0ms) via PopupHandoff when another pill is hovered");
ok(/function probeStationaryHover\(/.test(bar) && /function hoverProbeContains\(/.test(bar) && /hoverProbeContains\(root\)/.test(bap), "Bar probes stationary cursor after overlay/popup close so BarActionPill and BarTip recover hover immediately");

ok(/signal powerClicked\(\)/.test(sb) && /signal settingsClicked\(\)/.test(sb) && /signal dockClicked\(\)/.test(sb), "Status_Bar declares powerClicked, settingsClicked, dockClicked signals");
ok(/readonly property Item powerToggle: powerPill/.test(sb) && /readonly property Item settingsToggle: settingsPill/.test(sb) && /readonly property Item dockToggle: dockPill/.test(sb), "Status_Bar exposes powerToggle, settingsToggle, dockToggle anchors");
ok(/case "power":\s*return \[powerPill\]/.test(sb) && /case "settings":\s*return \[settingsPill\]/.test(sb) && /case "dock":\s*return \[dockPill\]/.test(sb), "Status_Bar maps power, settings, dock in itemsOf");

ok(/property var launcher: null/.test(bar) && /property bool controlCenterDockOpen: false/.test(bar), "Bar tracks launcher and controlCenterDockOpen");
ok(/onPowerClicked:/.test(bar) && /onSettingsClicked:/.test(bar) && /onDockClicked:/.test(bar), "Bar handles Power, Settings, and Dock pill clicks");
ok(/DockService\.triggerBarDock\(/.test(bar), "Bar delegates non-Decked Dock pill click to DockService.triggerBarDock");
ok(/win\.toggleControlCenter\("power"\)/.test(bar) && /win\.toggleControlCenter\("dock"\)/.test(bar), "Bar routes Power and Decked-Dock pills through toggleControlCenter");

// 2. 2D Dock Positioning (Top/Bottom/Left/Right + Align + Decked) & IPC
ok(/"dock\.align": "center"/.test(ss), "SettingsService defaults dock.align to center");
ok(/signal barDockToggleRequested\(string screenName\)/.test(dockSvc) && /function triggerBarDock\(screenName\)/.test(dockSvc), "DockService exposes barDockToggleRequested and triggerBarDock");

ok(/property string align: "center"/.test(sg) && /edge === "decked"/.test(sg), "ScreenGlyph supports align offset and decked cyberdeck glyph");
ok(/property string align: "center"/.test(epk) && /align: pk\.align/.test(epk), "EditPickKey forwards align to ScreenGlyph");
ok(/glyphAlign/.test(sChoice) && /glyphAlign/.test(sChip), "SettingChoice and SettingChip forward glyphAlign to ScreenGlyph");

ok(/id: "decked"/.test(edb) && /label: "Decked"/.test(edb) && /"dock\.align"/.test(edb), "EditDockBoard offers Decked position and dock.align selector");
ok(/id: "decked"/.test(spd) && /label: "Decked"/.test(spd) && /"dock\.align"/.test(spd), "SettingsPageDesktop offers Decked position and dock.align selector");
ok(/const saved = SettingsService\.get\("dock\.position"\)[\s\S]{0,200}if \(saved === "decked"\)\s*return list/.test(shell), "shell.qml suppresses standalone edge Dock windows when dock.position is decked");
ok(/launcher:\s*cyberLauncher/.test(shell), "shell.qml passes cyberLauncher into Bar for Decked Dock tools");
ok(/function align\(dir: string\): void/.test(shell) && /edge === "decked"/.test(shell), "shell.qml IPC dock handler supports decked position and dock align");

// 3. Coherent Screen-Edge HUD Notch Rotation (Pill.qml + Dock.qml)
ok(/root\.hudNotchEdge === "top"/.test(pill), "Pill.qml implements top-edge HUD notch orientation");
const topMatches = pill.match(/root\.hudNotchEdge === "top"/g) || [];
ok(topMatches.length >= 3, "Pill.qml handles hudNotchEdge === 'top' across shadow, face, and accent corners (" + topMatches.length + " matches)");
ok(/hudNotchEdge:\s*dockWindow\.position/.test(dock), "Dock.qml binds hudNotchEdge directly to dockWindow.position so notch clings to screen edge");
ok(/readonly property string align:/.test(dock) && /barRevealed/.test(dock) && /onBarDockToggleRequested/.test(dock), "Dock.qml supports 2D align placement and Bar Dock pill reveal toggle");
ok(/target:\s*dockPill[\s\S]{0,80}property:\s*"x"[\s\S]{0,80}when:\s*!dockWindow\.vertical/.test(dock) && /target:\s*dockPill[\s\S]{0,80}property:\s*"y"[\s\S]{0,80}when:\s*dockWindow\.vertical/.test(dock), "Dock.qml positions along-edge align with conditional x/y Bindings instead of conflicting opposite anchors");
ok(/barCornerClearance:\s*\(!dockWindow\.dockPinned && SettingsService\.flag\("bar\.visible"\)\)/.test(dock), "Dock.qml avoids double-padding corner clearance when Dock is pinned or Bar is hidden");

// 4. Special-Case Decked Dock (DockStrip + ControlCenterPopup + ControlUserCard)
ok(/property bool dockDecked: false/.test(uc) && /property bool dockOpen: false/.test(uc) && /signal dockToggled\(\)/.test(uc), "ControlUserCard exposes dockDecked, dockOpen, and dockToggled");
ok(/id: deckBtn/.test(uc) && /visible: card\.dockDecked/.test(uc) && /"DECK"/.test(uc) && /card\.dockToggled\(\)/.test(uc), "ControlUserCard splits bottom power bar with DECK button when docked in Cyberdeck");
ok(/id: topDockStrip[\s\S]{0,140}open: root\.dockDecked && root\.dockOpen && root\.barEdge !== "top"/.test(cc), "ControlCenterPopup attaches topDockStrip for Bottom, Left, and Right Bar positions");
ok(/id: bottomDockStrip[\s\S]{0,140}open: root\.dockDecked && root\.dockOpen && root\.barEdge === "top"/.test(cc), "ControlCenterPopup attaches bottomDockStrip when Bar is at Top");
ok(!/root\.powerOpen\s*=/.test(cc) && !/root\.dockOpen\s*=/.test(cc), "ControlCenterPopup never imperatively overwrites powerOpen/dockOpen (preserves Bar.qml bindings)");
ok(/signal powerToggleRequested\(\)/.test(cc) && /signal dockToggleRequested\(\)/.test(cc) && /onPowerToggleRequested:/.test(bar) && /onDockToggleRequested:/.test(bar), "Bar.qml owns controlCenterPowerOpen/controlCenterDockOpen via signals from ControlCenterPopup");

// Decked DockStrip pinned-only guarantee (never grabs running windows or applets)
const dsCode = ds.replace(/\/\/[^\n]*/g, "");
ok(/PinnedAppsService\.pinned/.test(dsCode), "DockStrip renders pinned items from PinnedAppsService");
ok(!/Hyprland\.toplevels/.test(dsCode) && !/autoSlots/.test(dsCode), "DockStrip never grabs unpinned running window icons (zero Hyprland.toplevels/autoSlots)");
ok(!/Mpris/.test(dsCode) && !/MediaSource/.test(dsCode), "DockStrip never grabs media/applet widgets");

// 5. Coinhabited Media Applet on WorkspaceClip & LauncherBar when Dock is Decked
ok(/SettingsService\.get\("dock\.position"\) === "decked"[\s\S]{0,40}SettingsService\.flag\("dock\.media"\)/.test(msa), "MediaSlotAdapter activates only when Dock is Decked and dock.media is enabled");
ok(/Owner\.resolve\(p, toplevels\)/.test(msa) && /function playerForSlot\(/.test(msa), "MediaSlotAdapter resolves MPRIS players to owning windows via MediaOwner");
ok(/id: pulseHalo/.test(msb) && /root\.player\.togglePlaying\(\)/.test(msb), "MediaSlotBadge renders pulsing Play/Pause corner badge with direct toggle click");
ok(/MediaSlotAdapter\s*\{/.test(clip) && /MediaSlotBadge\s*\{/.test(clip) && /DockMediaCard\s*\{/.test(clip) && /Region\s*\{\s*item:\s*mediaCardMask\s*\}/.test(clip), "WorkspaceClip wires coinhabited MediaSlotBadge and interactive DockMediaCard");
ok(/MediaSlotAdapter\s*\{/.test(lbar) && /MediaSlotBadge\s*\{/.test(lbar) && /DockMediaCard\s*\{/.test(lbar) && /Region\s*\{\s*item:\s*mediaCardMask\s*\}/.test(lbar), "LauncherBar wires coinhabited MediaSlotBadge and interactive DockMediaCard");

console.log("bar_center_pills_and_decked_dock_test: all " + passed + " checks passed");
