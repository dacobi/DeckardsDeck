#!/usr/bin/env bash
# Downloads and installs the latest standalone yt-dlp release from GitHub into
# ~/.local/bin/yt-dlp, verifying SHA2-256SUMS and skipping when already up to date.
#
# Usage:
#   install-ytdlp.sh [--dry-run] [--force] [--check]
#
# Environment overrides (useful for mirrors and automated tests):
#   YTDLP_REPO          GitHub owner/repo (default: yt-dlp/yt-dlp)
#   YTDLP_BIN_DIR       install directory (default: ~/.local/bin)
#   YTDLP_STATE_DIR     tag state directory (default: ~/.local/share/sekaipop)
#   YTDLP_BASE_URL      override download base URL (skips GitHub redirect lookup)
#   YTDLP_TAG_OVERRIDE  tag name to record when YTDLP_BASE_URL is set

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

REPO="${YTDLP_REPO:-yt-dlp/yt-dlp}"
BIN_DIR="${YTDLP_BIN_DIR:-$HOME/.local/bin}"
STATE_DIR="${YTDLP_STATE_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/sekaipop}"
DEST="$BIN_DIR/yt-dlp"
TAG_FILE="$STATE_DIR/yt-dlp.tag"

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

# Architecture -> release asset name on yt-dlp/yt-dlp
RAW_ARCH=$(uname -m 2>/dev/null || echo unknown)
case "$RAW_ARCH" in
    x86_64|amd64)   ASSET="yt-dlp_linux" ;;
    aarch64|arm64)  ASSET="yt-dlp_linux_aarch64" ;;
    *)              ASSET="yt-dlp" ;;
esac

if [ -n "${YTDLP_BASE_URL:-}" ]; then
    BASE_URL="${YTDLP_BASE_URL%/}"
    LATEST_TAG="${YTDLP_TAG_OVERRIDE:-custom}"
else
    BASE_URL="https://github.com/$REPO/releases/latest/download"
    LATEST_TAG=""
fi

if [ "$DRY" = 1 ]; then
    info "would check latest release on github.com/$REPO ($ASSET)"
    info "would verify SHA2-256SUMS and install to $DEST"
    exit 0
fi

if ! have curl; then
    if [ "$CHECK" = 1 ]; then
        printf 'repo=%s\nstatus=error\nreason=curl is not installed\n' "$REPO"
        exit 0
    fi
    err "curl is required to download yt-dlp"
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

INST_YES="no"
INST_VER=""
if [ -x "$DEST" ]; then
    INST_YES="yes"
    INST_VER=$("$DEST" --version 2>/dev/null | head -n1 | tr -d ' \t\r\n' || true)
fi
EFFECTIVE_TAG="${INSTALLED_TAG:-$INST_VER}"

if [ "$CHECK" = 1 ]; then
    printf 'repo=%s\n' "$REPO"
    printf 'installed=%s\n' "$INST_YES"
    printf 'version=%s\n' "$INST_VER"
    printf 'tag=%s\n' "$EFFECTIVE_TAG"
    printf 'latest=%s\n' "$LATEST_TAG"
    if [ -z "$LATEST_TAG" ]; then
        printf 'status=error\n'
        printf 'reason=couldn'\''t reach github.com/%s\n' "$REPO"
    elif [ "$INST_YES" != "yes" ]; then
        printf 'status=missing\n'
    elif [ -z "$EFFECTIVE_TAG" ] || [ "$EFFECTIVE_TAG" != "$LATEST_TAG" ]; then
        printf 'status=behind\n'
    else
        printf 'status=current\n'
    fi
    exit 0
fi

if [ "$FORCE" = 0 ] && [ -n "$LATEST_TAG" ] && [ "$INST_YES" = "yes" ] && [ "$EFFECTIVE_TAG" = "$LATEST_TAG" ]; then
    if [ ! -f "$TAG_FILE" ]; then
        mkdir -p "$STATE_DIR" 2>/dev/null || true
        printf '%s\n' "$LATEST_TAG" > "$TAG_FILE" 2>/dev/null || true
    fi
    ok "yt-dlp is already up to date (${INST_VER:-$LATEST_TAG}, release $LATEST_TAG -> $DEST)"
    exit 0
fi

TMP_DIR=$(mktemp -d "${TMPDIR:-/tmp}/sekaipop-ytdlp.XXXXXX") || { err "could not create temp directory"; exit 1; }
cleanup() { rm -rf "$TMP_DIR"; }
trap cleanup EXIT INT TERM

BIN_CANDIDATE="$TMP_DIR/$ASSET"
SUMS_FILE="$TMP_DIR/SHA2-256SUMS"

info "downloading $ASSET from ${BASE_URL}..."
if ! curl -fsSL --max-time 90 -o "$BIN_CANDIDATE" "$BASE_URL/$ASSET" 2>/dev/null; then
    if [ "$INST_YES" = "yes" ]; then
        warn "could not download latest yt-dlp from $REPO (offline or unreachable)"
        ok "keeping existing yt-dlp at $DEST (${INST_VER:-unknown})"
        exit 0
    fi
    err "could not download $ASSET from https://github.com/$REPO/releases/latest"
    exit 1
fi

# Verify integrity against SHA2-256SUMS (or SHA256SUMS) when present in the release
SUMS_NAME=""
if curl -fsSL --max-time 30 -o "$SUMS_FILE" "$BASE_URL/SHA2-256SUMS" 2>/dev/null; then
    SUMS_NAME="SHA2-256SUMS"
elif curl -fsSL --max-time 30 -o "$SUMS_FILE" "$BASE_URL/SHA256SUMS" 2>/dev/null; then
    SUMS_NAME="SHA256SUMS"
fi

if [ -n "$SUMS_NAME" ]; then
    expected=$(awk -v f="$ASSET" '{ name=$2; sub(/^\*/, "", name); if (name == f) { print tolower($1); exit } }' "$SUMS_FILE")
    if [ -z "$expected" ]; then
        err "$SUMS_NAME did not contain an entry for $ASSET — aborting install"
        exit 1
    fi
    if have sha256sum; then
        actual=$(sha256sum "$BIN_CANDIDATE" | awk '{ print tolower($1) }')
        if [ "$actual" != "$expected" ]; then
            err "SHA-256 mismatch for $ASSET (expected $expected, got $actual) — aborting install"
            exit 1
        fi
        ok "SHA-256 verified ($ASSET)"
    else
        warn "sha256sum not found; skipped checksum verification"
    fi
else
    warn "SHA2-256SUMS not found in release; proceeding without checksum verification"
fi

chmod 0755 "$BIN_CANDIDATE"
if ! VER_OUT=$("$BIN_CANDIDATE" --version 2>/dev/null | head -n1 | tr -d '\r'); then
    err "downloaded yt-dlp binary failed to run (--version)"
    exit 1
fi

mkdir -p "$BIN_DIR" "$STATE_DIR"
STAGE="$BIN_DIR/.yt-dlp.new.$$"
cp -f "$BIN_CANDIDATE" "$STAGE" || { err "could not stage binary in $BIN_DIR"; exit 1; }
chmod 0755 "$STAGE"
mv -f "$STAGE" "$DEST" || { rm -f "$STAGE"; err "could not move yt-dlp into $DEST"; exit 1; }

REC_TAG="${LATEST_TAG:-$VER_OUT}"
if [ -n "$REC_TAG" ]; then
    printf '%s\n' "$REC_TAG" > "$TAG_FILE" 2>/dev/null || true
fi

ok "installed yt-dlp ${VER_OUT:-$REC_TAG}${LATEST_TAG:+ (release $LATEST_TAG)} -> $DEST"
case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) warn "$BIN_DIR is not in your current shell PATH (Hyprland's env.lua adds it on next login)" ;;
esac
exit 0
