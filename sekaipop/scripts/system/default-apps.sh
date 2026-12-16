#!/usr/bin/env bash
# Detects installed default-app candidates and applies the user's choices across:
#   - Hyprland (~/.config/hypr/sekaipop_apps.lua + sekaipop:apps block in sekaipop_overrides.lua/.conf)
#   - XDG defaults (xdg-settings default-web-browser, xdg-mime inode/directory)
#
# Usage:
#   default-apps.sh detect
#   default-apps.sh apply <terminal> <browser> <fileManager> <codeEditor> <textEditor>

set -u

cmd="${1:-}"

case "$cmd" in
    detect)
        python3 - <<'PY'
import json, os, shutil, subprocess

APP_DIRS = [
    os.path.expanduser("~/.local/share/applications"),
    "/usr/local/share/applications",
    "/usr/share/applications",
    "/var/lib/flatpak/exports/share/applications",
    os.path.expanduser("~/.local/share/flatpak/exports/share/applications"),
]

def find_desktop(candidates):
    for dname in candidates:
        for base in APP_DIRS:
            if os.path.isfile(os.path.join(base, dname)):
                return dname
    return ""

CATALOG = {
    "terminal": [
        ("kitty", "Kitty", []),
        ("foot", "Foot", []),
        ("alacritty", "Alacritty", []),
        ("ghostty", "Ghostty", []),
        ("wezterm", "WezTerm", []),
        ("konsole", "Konsole", []),
        ("kgx", "GNOME Console", []),
        ("gnome-terminal", "GNOME Terminal", []),
        ("xfce4-terminal", "XFCE Terminal", []),
        ("xterm", "XTerm", []),
    ],
    "browser": [
        ("firefox", "Firefox", ["firefox.desktop", "org.mozilla.firefox.desktop"]),
        ("zen-browser", "Zen Browser", ["zen.desktop", "zen-browser.desktop", "app.zen_browser.zen.desktop"]),
        ("google-chrome-stable", "Google Chrome", ["google-chrome.desktop"]),
        ("brave", "Brave", ["brave-browser.desktop", "brave.desktop"]),
        ("chromium", "Chromium", ["chromium.desktop"]),
        ("vivaldi-stable", "Vivaldi", ["vivaldi-stable.desktop"]),
        ("librewolf", "LibreWolf", ["librewolf.desktop", "io.gitlab.librewolf-community.desktop"]),
        ("microsoft-edge-stable", "Microsoft Edge", ["microsoft-edge.desktop"]),
        ("opera", "Opera", ["opera.desktop"]),
        ("epiphany", "GNOME Web", ["org.gnome.Epiphany.desktop"]),
    ],
    "fileManager": [
        ("nautilus", "Files (Nautilus)", ["org.gnome.Nautilus.desktop"]),
        ("dolphin", "Dolphin", ["org.kde.dolphin.desktop"]),
        ("thunar", "Thunar", ["thunar.desktop"]),
        ("nemo", "Nemo", ["nemo.desktop"]),
        ("pcmanfm-qt", "PCManFM-Qt", ["pcmanfm-qt.desktop"]),
        ("pcmanfm", "PCManFM", ["pcmanfm.desktop"]),
        ("cosmic-files", "COSMIC Files", ["com.system76.CosmicFiles.desktop"]),
    ],
    "codeEditor": [
        ("code", "VS Code", []),
        ("codium", "VSCodium", []),
        ("cursor", "Cursor", []),
        ("antigravity", "Antigravity", []),
        ("windsurf", "Windsurf", []),
        ("zeditor", "Zed", []),
        ("zed", "Zed", []),
        ("kate", "Kate", []),
        ("subl", "Sublime Text", []),
        ("neovide", "Neovide", []),
        ("emacs", "Emacs", []),
    ],
    "textEditor": [
        ("gnome-text-editor", "GNOME Text Editor", []),
        ("kate", "Kate", []),
        ("kwrite", "KWrite", []),
        ("mousepad", "Mousepad", []),
        ("xed", "Xed", []),
        ("gedit", "gedit", []),
        ("featherpad", "FeatherPad", []),
        ("leafpad", "Leafpad", []),
        ("code", "VS Code", []),
        ("emacs", "Emacs", []),
    ],
}

out = {}
for kind, items in CATALOG.items():
    seen_labels = set()
    found = []
    for exe, label, desktops in items:
        if shutil.which(exe):
            if label in seen_labels and kind == "codeEditor" and exe == "zed":
                continue
            seen_labels.add(label)
            entry = {"id": exe, "label": label}
            if desktops:
                dt = find_desktop(desktops)
                if dt:
                    entry["desktop"] = dt
            found.append(entry)
    out[kind] = found

def run_out(args):
    try:
        return subprocess.check_output(args, text=True, stderr=subprocess.DEVNULL).strip()
    except Exception:
        return ""

out["systemBrowser"] = run_out(["xdg-settings", "get", "default-web-browser"]) if shutil.which("xdg-settings") else ""
out["systemFileManager"] = run_out(["xdg-mime", "query", "default", "inode/directory"]) if shutil.which("xdg-mime") else ""
print(json.dumps(out))
PY
        ;;

    apply)
        term="${2:-}"
        browser="${3:-}"
        fm="${4:-}"
        editor="${5:-}"
        texted="${6:-}"
        script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
        browser_launcher="$script_dir/launch-browser.sh"

        python3 - "$term" "$browser" "$fm" "$editor" "$texted" "$browser_launcher" <<'PY'
import os, shlex, shutil, subprocess, sys, tempfile

term, browser, fm, editor, texted = [a.strip() for a in sys.argv[1:6]]
browser_launcher = sys.argv[6].strip() if len(sys.argv) > 6 else ""
browser_cmd = (
    f"bash {shlex.quote(browser_launcher)} {shlex.quote(browser)}"
    if browser and browser_launcher and os.path.isfile(browser_launcher)
    else browser
)
cfg_home = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
hypr_dir = os.path.join(cfg_home, "hypr")
lua_cfg = os.path.join(hypr_dir, "hyprland.lua")
conf_cfg = os.path.join(hypr_dir, "hyprland.conf")
is_lua = os.path.isfile(lua_cfg)

APP_DIRS = [
    os.path.expanduser("~/.local/share/applications"),
    "/usr/local/share/applications",
    "/usr/share/applications",
    "/var/lib/flatpak/exports/share/applications",
    os.path.expanduser("~/.local/share/flatpak/exports/share/applications"),
]

DESKTOPS = {
    "firefox": ["firefox.desktop", "org.mozilla.firefox.desktop"],
    "zen-browser": ["zen.desktop", "zen-browser.desktop", "app.zen_browser.zen.desktop"],
    "google-chrome-stable": ["google-chrome.desktop"],
    "brave": ["brave-browser.desktop", "brave.desktop"],
    "chromium": ["chromium.desktop"],
    "vivaldi-stable": ["vivaldi-stable.desktop"],
    "librewolf": ["librewolf.desktop", "io.gitlab.librewolf-community.desktop"],
    "microsoft-edge-stable": ["microsoft-edge.desktop"],
    "opera": ["opera.desktop"],
    "epiphany": ["org.gnome.Epiphany.desktop"],
    "nautilus": ["org.gnome.Nautilus.desktop"],
    "dolphin": ["org.kde.dolphin.desktop"],
    "thunar": ["thunar.desktop"],
    "nemo": ["nemo.desktop"],
    "pcmanfm-qt": ["pcmanfm-qt.desktop"],
    "pcmanfm": ["pcmanfm.desktop"],
    "cosmic-files": ["com.system76.CosmicFiles.desktop"],
}

def find_desktop(exe):
    if not exe:
        return ""
    cands = list(DESKTOPS.get(exe, [])) + [exe + ".desktop"]
    for dname in cands:
        for base in APP_DIRS:
            if os.path.isfile(os.path.join(base, dname)):
                return dname
    return ""

def lua_str(s):
    return "[==[" + s + "]==]"

def write_atomic(path, content):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    old = ""
    if os.path.isfile(path):
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            old = f.read()
    if old == content:
        return False
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".sekaipop_apps.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(content)
        os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except Exception:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise
    return True

def replace_block(path, begin, end, block):
    old = ""
    if os.path.isfile(path):
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            old = f.read()
    lines = old.splitlines(True)
    out = []
    skip = False
    inserted = False
    for line in lines:
        if begin in line:
            skip = True
            if not inserted and block:
                out.append(block)
                inserted = True
            continue
        if skip:
            if end in line:
                skip = False
            continue
        out.append(line)
    if not inserted and block:
        if out and not out[-1].endswith("\n"):
            out[-1] += "\n"
        out.append(block)
    return write_atomic(path, "".join(out))

changed = False
if os.path.isdir(hypr_dir) and (is_lua or os.path.isfile(conf_cfg)):
    BEGIN = "sekaipop:apps:begin"
    END = "sekaipop:apps:end"

    if is_lua:
        # 1. Early variable overrides (loaded right after custom.variables in hyprland.lua)
        apps_lua = os.path.join(hypr_dir, "sekaipop_apps.lua")
        var_lines = []
        if term:
            var_lines.append("terminalName = " + lua_str(term))
            var_lines.append("terminal = " + lua_str(term))
        if browser_cmd:
            var_lines.append("browser = " + lua_str(browser_cmd))
        if fm:
            var_lines.append("fileManager = " + lua_str(fm))
        if editor:
            var_lines.append("codeEditor = " + lua_str(editor))
        if texted:
            var_lines.append("textEditor = " + lua_str(texted))
        if var_lines:
            content = "-- Written by Settings > General > Default apps. Do not edit manually.\n" + "\n".join(var_lines) + "\n"
            if write_atomic(apps_lua, content):
                changed = True
        elif os.path.isfile(apps_lua):
            os.unlink(apps_lua)
            changed = True

        # 2. Override block in sekaipop_overrides.lua so existing hyprland.lua installs also apply live
        b_lines = []
        if term:
            b_lines.append('hl.env("TERMINAL", ' + lua_str(term) + ")")
            for combo, desc in [
                ("SUPER + Return", "Apps: Terminal"),
                ("SUPER + T", "Apps (more): Terminal"),
                ("CTRL + ALT + T", "Apps (more): Terminal"),
            ]:
                b_lines.append("pcall(hl.unbind, " + lua_str(combo) + ")")
                b_lines.append("pcall(hl.bind, " + lua_str(combo) + ", hl.dsp.exec_cmd(" + lua_str(term) + "), { description = " + lua_str(desc) + " })")
        if fm:
            b_lines.append('pcall(hl.unbind, [==[SUPER + E]==])')
            b_lines.append('pcall(hl.bind, [==[SUPER + E]==], hl.dsp.exec_cmd(' + lua_str(fm) + '), { description = [==[Apps: File manager]==] })')
        if browser_cmd:
            b_lines.append('pcall(hl.unbind, [==[SUPER + W]==])')
            b_lines.append('pcall(hl.bind, [==[SUPER + W]==], hl.dsp.exec_cmd(' + lua_str(browser_cmd) + '), { description = [==[Apps: Browser]==] })')
        if editor:
            b_lines.append('pcall(hl.unbind, [==[SUPER + C]==])')
            b_lines.append('pcall(hl.bind, [==[SUPER + C]==], hl.dsp.exec_cmd(' + lua_str(editor) + '), { description = [==[Apps: Code editor]==] })')
        if texted:
            b_lines.append('pcall(hl.unbind, [==[SUPER + X]==])')
            b_lines.append('pcall(hl.bind, [==[SUPER + X]==], hl.dsp.exec_cmd(' + lua_str(texted) + '), { description = [==[Apps: Text editor]==] })')

        block = ""
        if b_lines:
            block = "-- " + BEGIN + "  (Settings > General > Default apps)\n" + "\n".join(b_lines) + "\n-- " + END + "\n"
        if replace_block(os.path.join(hypr_dir, "sekaipop_overrides.lua"), BEGIN, END, block):
            changed = True
    else:
        def conf_val(s):
            return s.replace("#", "##")
        b_lines = []
        if term:
            b_lines.append("env = TERMINAL," + conf_val(term))
            for mods, key, desc in [
                ("SUPER", "Return", "Apps: Terminal"),
                ("SUPER", "T", "Apps (more): Terminal"),
                ("CTRL ALT", "T", "Apps (more): Terminal"),
            ]:
                b_lines.append(f"unbind = {mods}, {key}")
                b_lines.append(f"bindd = {mods}, {key}, {desc}, exec, {conf_val(term)}")
        if fm:
            b_lines.append("unbind = SUPER, E")
            b_lines.append("bindd = SUPER, E, Apps: File manager, exec, " + conf_val(fm))
        if browser_cmd:
            b_lines.append("unbind = SUPER, W")
            b_lines.append("bindd = SUPER, W, Apps: Browser, exec, " + conf_val(browser_cmd))
        if editor:
            b_lines.append("unbind = SUPER, C")
            b_lines.append("bindd = SUPER, C, Apps: Code editor, exec, " + conf_val(editor))
        if texted:
            b_lines.append("unbind = SUPER, X")
            b_lines.append("bindd = SUPER, X, Apps: Text editor, exec, " + conf_val(texted))

        block = ""
        if b_lines:
            block = "# " + BEGIN + "  (Settings > General > Default apps)\n" + "\n".join(b_lines) + "\n# " + END + "\n"
        if replace_block(os.path.join(hypr_dir, "sekaipop_overrides.conf"), BEGIN, END, block):
            changed = True

# XDG defaults (best effort)
if browser:
    dt = find_desktop(browser)
    if dt:
        if shutil.which("xdg-settings"):
            subprocess.run(["xdg-settings", "set", "default-web-browser", dt], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if shutil.which("xdg-mime"):
            subprocess.run(["xdg-mime", "default", dt, "x-scheme-handler/http", "x-scheme-handler/https"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

if fm:
    dt = find_desktop(fm)
    if dt and shutil.which("xdg-mime"):
        subprocess.run(["xdg-mime", "default", dt, "inode/directory"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

if changed and shutil.which("hyprctl") and os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
    subprocess.run(["hyprctl", "reload"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
PY
        ;;

    *)
        echo "usage: $0 detect | apply <terminal> <browser> <fileManager> <codeEditor> <textEditor>" >&2
        exit 2
        ;;
esac
exit 0
