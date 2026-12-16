#!/usr/bin/env bash
# Downloads and installs the latest precompiled forked hyprflow release into
# ~/.local/bin/hyprflow, verifying SHA256SUMS and skipping when already up to date.
#
# Usage:
#   install-hyprflow.sh [--dry-run] [--force] [--check]
#
# Environment overrides (useful for forks and automated tests):
#   HYPRFLOW_REPO          GitHub owner/repo (default: dacobi/hyprflow)
#   HYPRFLOW_BIN_DIR       install directory (default: ~/.local/bin)
#   HYPRFLOW_STATE_DIR     tag state directory (default: ~/.local/share/sekaipop)
#   HYPRFLOW_BASE_URL      override download base URL (skips GitHub redirect lookup)
#   HYPRFLOW_TAG_OVERRIDE  tag name to record when HYPRFLOW_BASE_URL is set

set -u

DRY=0
FORCE=0
CHECK=0
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) DRY=1 ;;
        --force)   FORCE=1 ;;
        --check)   CHECK=1 ;;
        -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
        *) echo "unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

REPO="${HYPRFLOW_REPO:-dacobi/hyprflow}"
BIN_DIR="${HYPRFLOW_BIN_DIR:-$HOME/.local/bin}"
STATE_DIR="${HYPRFLOW_STATE_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/sekaipop}"
DEST="$BIN_DIR/hyprflow"
TAG_FILE="$STATE_DIR/hyprflow.tag"

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    B=$'\e[1m'; D=$'\e[2m'; Z=$'\e[0m'
    Y=$'\e[38;5;221m'; R=$'\e[38;5;203m'; GR=$'\e[38;5;114m'
else
    B=; D=; Z=; Y=; R=; GR=
fi
have() { command -v "$1" >/dev/null 2>&1; }
info() { printf '  %s•%s %s\n' "$D" "$Z" "$1"; }
ok()   { printf '  %s✔%s %s\n' "$GR" "$Z" "$1"; }
warn() { printf '  %s!%s %s%s%s\n' "$Y" "$Z" "$Y" "$1" "$Z"; }
err()  { printf '  %s✘%s %s%s%s\n' "$R" "$Z" "$R" "$1" "$Z" >&2; }

is_fork_binary() {
    local bin=$1
    [ -x "$bin" ] \
        && "$bin" save --help 2>&1 | grep -q -- '--workspace' \
        && "$bin" restore --help 2>&1 | grep -q -- '--workspace'
}

existing_fork_path() {
    if is_fork_binary "$DEST"; then
        printf '%s' "$DEST"
        return 0
    fi
    local p
    p=$(command -v hyprflow 2>/dev/null || true)
    if [ -n "$p" ] && is_fork_binary "$p"; then
        printf '%s' "$p"
        return 0
    fi
    return 1
}

# Architecture -> release asset name
RAW_ARCH=$(uname -m 2>/dev/null || echo unknown)
case "$RAW_ARCH" in
    x86_64|amd64)   ARCH="x86_64" ;;
    aarch64|arm64)  ARCH="aarch64" ;;
    *)
        warn "no precompiled hyprflow release for architecture '$RAW_ARCH'"
        info "install from source with: cargo install --git https://github.com/$REPO"
        exit 0
        ;;
esac

ASSET="hyprflow-linux-${ARCH}.tar.gz"
if [ -n "${HYPRFLOW_BASE_URL:-}" ]; then
    BASE_URL="${HYPRFLOW_BASE_URL%/}"
    LATEST_TAG="${HYPRFLOW_TAG_OVERRIDE:-custom}"
else
    BASE_URL="https://github.com/$REPO/releases/latest/download"
    LATEST_TAG=""
fi

if [ "$DRY" = 1 ]; then
    info "would check latest release on github.com/$REPO ($ASSET)"
    info "would verify SHA256SUMS and install to $DEST"
    exit 0
fi

if ! have curl; then
    if [ "$CHECK" = 1 ]; then
        printf 'repo=%s\nstatus=error\nreason=curl is not installed\n' "$REPO"
        exit 0
    fi
    err "curl is required to download hyprflow"
    exit 1
fi

# Probe latest tag via GitHub /releases/latest redirect (fast HEAD request)
if [ -z "$LATEST_TAG" ]; then
    eff_url=$(curl -fsSLI --max-time 15 -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest" 2>/dev/null || true)
    case "$eff_url" in
        */releases/tag/*)
            LATEST_TAG="${eff_url##*/releases/tag/}"
            LATEST_TAG="${LATEST_TAG%%\?*}"
            ;;
    esac
fi

INSTALLED_TAG=""
[ -f "$TAG_FILE" ] && INSTALLED_TAG=$(tr -d ' \t\r\n' < "$TAG_FILE" 2>/dev/null || true)

if [ "$CHECK" = 1 ]; then
    inst_yes="no"
    fork_yes="no"
    inst_ver=""
    if [ -x "$DEST" ]; then
        inst_yes="yes"
        inst_ver=$("$DEST" --version 2>/dev/null | head -n1 | awk '{print $NF}')
        if is_fork_binary "$DEST"; then
            fork_yes="yes"
        fi
    fi
    printf 'repo=%s\n' "$REPO"
    printf 'installed=%s\n' "$inst_yes"
    printf 'fork=%s\n' "$fork_yes"
    printf 'version=%s\n' "$inst_ver"
    printf 'tag=%s\n' "$INSTALLED_TAG"
    printf 'latest=%s\n' "$LATEST_TAG"
    if [ -z "$LATEST_TAG" ]; then
        printf 'status=error\n'
        printf 'reason=couldn'\''t reach github.com/%s\n' "$REPO"
    elif [ "$inst_yes" != "yes" ]; then
        printf 'status=missing\n'
    elif [ "$fork_yes" != "yes" ] || [ "$INSTALLED_TAG" != "$LATEST_TAG" ]; then
        printf 'status=behind\n'
    else
        printf 'status=current\n'
    fi
    exit 0
fi

if [ "$FORCE" = 0 ] && [ -n "$LATEST_TAG" ] && [ "$INSTALLED_TAG" = "$LATEST_TAG" ] && is_fork_binary "$DEST"; then
    ver=$("$DEST" --version 2>/dev/null | head -n1 || echo "$LATEST_TAG")
    ok "hyprflow is already up to date ($ver, release $LATEST_TAG -> $DEST)"
    exit 0
fi

TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/sekaipop-hyprflow.XXXXXX") || { err "could not create temp directory"; exit 1; }
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT INT TERM

TARBALL="$TMP_DIR/$ASSET"
SUMS_FILE="$TMP_DIR/SHA256SUMS"

info "downloading $ASSET from ${BASE_URL}..."
if ! curl -fsSL --max-time 60 -o "$TARBALL" "$BASE_URL/$ASSET" 2>/dev/null; then
    if found=$(existing_fork_path); then
        warn "could not download latest hyprflow from $REPO (offline or no release published yet)"
        ok "keeping existing forked hyprflow at $found"
        exit 0
    fi
    err "could not download $ASSET from https://github.com/$REPO/releases/latest"
    info "publish a release on github.com/$REPO or build from source:"
    info "  cargo install --git https://github.com/$REPO"
    exit 1
fi

# Verify integrity against SHA256SUMS when present in the release
if curl -fsSL --max-time 30 -o "$SUMS_FILE" "$BASE_URL/SHA256SUMS" 2>/dev/null; then
    expected=$(awk -v f="$ASSET" '{ name=$2; sub(/^\*/, "", name); if (name == f) { print tolower($1); exit } }' "$SUMS_FILE")
    if [ -z "$expected" ]; then
        err "SHA256SUMS did not contain an entry for $ASSET — aborting install"
        exit 1
    fi
    if have sha256sum; then
        actual=$(sha256sum "$TARBALL" | awk '{ print tolower($1) }')
        if [ "$actual" != "$expected" ]; then
            err "SHA-256 mismatch for $ASSET (expected $expected, got $actual) — aborting install"
            exit 1
        fi
        ok "SHA-256 verified ($ASSET)"
    else
        warn "sha256sum not found; skipped checksum verification"
    fi
else
    warn "SHA256SUMS not found in release; proceeding without checksum verification"
fi

EXTRACT_DIR="$TMP_DIR/extract"
mkdir -p "$EXTRACT_DIR"
if ! tar -xzf "$TARBALL" -C "$EXTRACT_DIR" 2>/dev/null; then
    err "failed to extract $ASSET"
    exit 1
fi

BIN_CANDIDATE=""
if [ -f "$EXTRACT_DIR/hyprflow" ]; then
    BIN_CANDIDATE="$EXTRACT_DIR/hyprflow"
else
    BIN_CANDIDATE=$(find "$EXTRACT_DIR" -maxdepth 3 -type f -name 'hyprflow' | head -n1 || true)
fi

if [ -z "$BIN_CANDIDATE" ] || [ ! -f "$BIN_CANDIDATE" ]; then
    err "archive $ASSET did not contain a 'hyprflow' executable"
    exit 1
fi

chmod 0755 "$BIN_CANDIDATE"
if ! VER_OUT=$("$BIN_CANDIDATE" --version 2>/dev/null | head -n1); then
    err "downloaded hyprflow binary failed to run (--version)"
    exit 1
fi

if ! is_fork_binary "$BIN_CANDIDATE"; then
    warn "downloaded hyprflow does not advertise '--workspace' on 'hyprflow save --help' (is this the forked release?)"
fi

mkdir -p "$BIN_DIR" "$STATE_DIR"
STAGE="$BIN_DIR/.hyprflow.new.$$"
cp -f "$BIN_CANDIDATE" "$STAGE" || { err "could not stage binary in $BIN_DIR"; exit 1; }
chmod 0755 "$STAGE"
mv -f "$STAGE" "$DEST" || { rm -f "$STAGE"; err "could not move hyprflow into $DEST"; exit 1; }

if [ -n "$LATEST_TAG" ]; then
    printf '%s\n' "$LATEST_TAG" > "$TAG_FILE" 2>/dev/null || true
fi

ok "installed ${VER_OUT:-hyprflow}${LATEST_TAG:+ (release $LATEST_TAG)} -> $DEST"
case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) warn "$BIN_DIR is not in your current shell PATH (Hyprland's env.lua adds it on next login)" ;;
esac
exit 0
