// Tests install-hyprflow.sh (fresh install, idempotent skip, tag upgrade,
// SHA-256 mismatch protection, offline fallback, dry-run) plus install.sh,
// env.lua, and check-deps.sh wiring.
// Run:  node sekaipop/tests/hyprflow-install-test/hyprflow_install_test.js
const fs = require("fs");
const os = require("os");
const path = require("path");
const crypto = require("crypto");
const assert = require("assert");
const { execFileSync, spawnSync } = require("child_process");

const top = path.join(__dirname, "..", "..");
const repoRoot = path.join(top, "..");
const script = path.join(top, "scripts/system/install-hyprflow.sh");

let n = 0;
const ok = (cond, msg) => { assert.ok(cond, msg); n++; };

const rawArch = os.arch() === "arm64" ? "aarch64" : "x86_64";
const assetName = `hyprflow-linux-${rawArch}.tar.gz`;

function makeMockRelease(dir, versionStr, corruptSum) {
    const stage = path.join(dir, "stage");
    fs.mkdirSync(stage, { recursive: true });
    const binPath = path.join(stage, "hyprflow");
    fs.writeFileSync(binPath, `#!/bin/sh
if [ "$1" = "--version" ]; then echo "hyprflow ${versionStr}"; exit 0; fi
if [ "$1" = "save" ] && [ "$2" = "--help" ]; then echo "Usage: hyprflow save [--workspace <MONITOR:ID>]"; exit 0; fi
if [ "$1" = "restore" ] && [ "$2" = "--help" ]; then echo "Usage: hyprflow restore [--workspace <MONITOR:ID>]"; exit 0; fi
exit 0
`, { mode: 0o755 });
    const tarPath = path.join(dir, assetName);
    execFileSync("tar", ["-C", stage, "-czf", tarPath, "hyprflow"]);
    const hash = crypto.createHash("sha256").update(fs.readFileSync(tarPath)).digest("hex");
    const writtenHash = corruptSum ? "0".repeat(64) : hash;
    fs.writeFileSync(path.join(dir, "SHA256SUMS"), `${writtenHash}  ${assetName}\n`);
    fs.rmSync(stage, { recursive: true, force: true });
}

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "sekaipop-hf-test-"));
try {
    const rel1 = path.join(tmp, "rel1");
    const rel2 = path.join(tmp, "rel2");
    const relBad = path.join(tmp, "relBad");
    const binDir = path.join(tmp, "bin");
    const stateDir = path.join(tmp, "state");

    makeMockRelease(rel1, "0.2.1-deck1", false);
    makeMockRelease(rel2, "0.2.2-deck1", false);
    makeMockRelease(relBad, "0.2.3-bad", true);

    const runInstaller = (args, extraEnv) => spawnSync("bash", [script, ...args], {
        encoding: "utf8",
        env: Object.assign({}, process.env, {
            NO_COLOR: "1",
            HYPRFLOW_BIN_DIR: binDir,
            HYPRFLOW_STATE_DIR: stateDir,
        }, extraEnv || {})
    });

    // 1. --dry-run does not create files
    const dryRes = runInstaller(["--dry-run"], { HYPRFLOW_BASE_URL: "file://" + rel1, HYPRFLOW_TAG_OVERRIDE: "v0.2.1-deck1" });
    ok(dryRes.status === 0, "--dry-run exits 0");
    ok(!fs.existsSync(path.join(binDir, "hyprflow")), "--dry-run creates no binary");

    // 1b. --check reports missing when hyprflow is not yet installed
    const chkMissing = runInstaller(["--check"], { HYPRFLOW_BASE_URL: "file://" + rel1, HYPRFLOW_TAG_OVERRIDE: "v0.2.1-deck1" });
    ok(chkMissing.status === 0 && chkMissing.stdout.includes("status=missing") && chkMissing.stdout.includes("latest=v0.2.1-deck1"),
        "--check reports status=missing before install");

    // 2. Fresh install downloads, verifies SHA256SUMS, installs executable, records tag
    const r1 = runInstaller([], { HYPRFLOW_BASE_URL: "file://" + rel1, HYPRFLOW_TAG_OVERRIDE: "v0.2.1-deck1" });
    ok(r1.status === 0, "fresh install exits 0: " + r1.stderr);
    ok(fs.existsSync(path.join(binDir, "hyprflow")), "binary installed in HYPRFLOW_BIN_DIR");
    ok(r1.stdout.includes("SHA-256 verified"), "verifies SHA-256 checksum");
    ok(execFileSync(path.join(binDir, "hyprflow"), ["--version"], { encoding: "utf8" }).trim() === "hyprflow 0.2.1-deck1",
        "installed binary runs and reports v0.2.1-deck1");
    ok(fs.readFileSync(path.join(stateDir, "hyprflow.tag"), "utf8").trim() === "v0.2.1-deck1", "records installed tag");

    // 3. Re-running on same tag skips download cleanly
    const rSame = runInstaller([], { HYPRFLOW_BASE_URL: "file://" + rel1, HYPRFLOW_TAG_OVERRIDE: "v0.2.1-deck1" });
    ok(rSame.status === 0 && rSame.stdout.includes("already up to date"), "same tag skips download idempotently");

    // 3b. --check reports current on same tag and behind on newer tag
    const chkCur = runInstaller(["--check"], { HYPRFLOW_BASE_URL: "file://" + rel1, HYPRFLOW_TAG_OVERRIDE: "v0.2.1-deck1" });
    ok(chkCur.status === 0 && chkCur.stdout.includes("status=current") && chkCur.stdout.includes("tag=v0.2.1-deck1"),
        "--check reports status=current when installed tag matches latest");
    const chkBeh = runInstaller(["--check"], { HYPRFLOW_BASE_URL: "file://" + rel2, HYPRFLOW_TAG_OVERRIDE: "v0.2.2-deck1" });
    ok(chkBeh.status === 0 && chkBeh.stdout.includes("status=behind") && chkBeh.stdout.includes("latest=v0.2.2-deck1"),
        "--check reports status=behind when a newer release exists");

    // 4. Newer tag updates binary automatically
    const r2 = runInstaller([], { HYPRFLOW_BASE_URL: "file://" + rel2, HYPRFLOW_TAG_OVERRIDE: "v0.2.2-deck1" });
    ok(r2.status === 0, "upgrade exits 0");
    ok(execFileSync(path.join(binDir, "hyprflow"), ["--version"], { encoding: "utf8" }).trim() === "hyprflow 0.2.2-deck1",
        "upgraded binary reports v0.2.2-deck1");
    ok(fs.readFileSync(path.join(stateDir, "hyprflow.tag"), "utf8").trim() === "v0.2.2-deck1", "updates tag file");

    // 5. Corrupted checksum aborts without overwriting working binary
    const rBad = runInstaller([], { HYPRFLOW_BASE_URL: "file://" + relBad, HYPRFLOW_TAG_OVERRIDE: "v0.2.3-bad" });
    ok(rBad.status !== 0 && rBad.stderr.includes("SHA-256 mismatch"), "mismatched SHA-256 aborts with error");
    ok(execFileSync(path.join(binDir, "hyprflow"), ["--version"], { encoding: "utf8" }).trim() === "hyprflow 0.2.2-deck1",
        "existing working binary untouched after SHA-256 mismatch");

    // 6. Offline / missing release keeps existing forked binary cleanly
    const rOff = runInstaller([], { HYPRFLOW_BASE_URL: "file://" + path.join(tmp, "missing"), HYPRFLOW_TAG_OVERRIDE: "v0.9.9" });
    ok(rOff.status === 0 && rOff.stdout.includes("keeping existing forked hyprflow"),
        "missing/offline release preserves existing forked binary gracefully");
} finally {
    fs.rmSync(tmp, { recursive: true, force: true });
}

// 7. Wiring checks in install.sh, env.lua, check-deps.sh, docs/hyprflow-release.md
const installSh = fs.readFileSync(path.join(repoRoot, "install.sh"), "utf8");
const envLua = fs.readFileSync(path.join(repoRoot, "hypr/hyprland/env.lua"), "utf8");
const checkDeps = fs.readFileSync(path.join(repoRoot, "check-deps.sh"), "utf8");
const docMd = fs.readFileSync(path.join(repoRoot, "docs/hyprflow-release.md"), "utf8");

ok(installSh.includes("--skip-hyprflow") && installSh.includes("install-hyprflow.sh"),
    "install.sh wires --skip-hyprflow and install-hyprflow.sh");
ok(envLua.includes("/.local/bin") && envLua.includes('hl.env("PATH"'),
    "env.lua prepends ~/.local/bin to PATH");
ok(checkDeps.includes("hyprflow") && checkDeps.includes("--workspace"),
    "check-deps.sh verifies forked hyprflow --workspace support");
ok(docMd.includes("x86_64-unknown-linux-musl") && docMd.includes("SHA256SUMS"),
    "docs/hyprflow-release.md documents musl release workflow and SHA256SUMS");

const updateSvc = fs.readFileSync(path.join(top, "services/UpdateService.qml"), "utf8");
const aboutPage = fs.readFileSync(path.join(top, "modules/sekai/settings/SettingsPageAbout.qml"), "utf8");
const settingsFace = fs.readFileSync(path.join(top, "modules/sekai/settings/SettingsFace.qml"), "utf8");
const updateCheckSh = fs.readFileSync(path.join(top, "scripts/system/update-check.sh"), "utf8");

ok(updateSvc.includes("checkHyprflow") && updateSvc.includes("updateHyprflow") && updateSvc.includes("anyUpdateAvailable"),
    "UpdateService checks and updates dacobi/hyprflow alongside shell updates");
ok(aboutPage.includes("hyprflow · ") && aboutPage.includes("UpdateService.updateHyprflow()") && (aboutPage.match(/label:\s*"Check for updates"/g) || []).length === 1,
    "SettingsPageAbout integrates hyprflow into the single Update card with one Check for updates button");
ok(settingsFace.includes("UpdateService.hyprflowNeedsUpdate"),
    "SettingsFace badges About tab when either shell or hyprflow has an update");
ok(updateCheckSh.includes("install-hyprflow.sh") && updateCheckSh.includes("seen-hyprflow"),
    "update-check.sh updates hyprflow on apply and persists seen-hyprflow state");

console.log("hyprflow-install: " + n + " checks passed");
