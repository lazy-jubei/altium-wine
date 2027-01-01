#!/bin/bash
# altium-wine.sh - Altium Designer on macOS (Apple Silicon) with plain Wine, no CrossOver.
#
# Usage:  bash altium-wine.sh [command]
#
#   (none)        setup if needed, install winetricks deps if needed, then run the installer
#   setup         download Wine, create the prefix, apply base config  (--force-wine re-downloads)
#   deps [verbs]  install winetricks verbs (default: WINETRICKS_VERBS in config.sh)
#   install [PATH] run an online setup .exe or the offline installer from a folder
#                  (default: the folder that contains this kit)
#   run           launch the installed Altium Designer (X2.EXE, or DXP.EXE for 17 and older)
#   stop          force quit Altium and every Wine process of this installation
#   routing-guard install|restore   manage the optional Altium 26.12.2 routing fix
#   hang-dump     backtrace every Wine thread; run this from a 2nd Terminal while something hangs
#   doctor        write system / Wine / prefix diagnostics to logs/
#   wine ARGS...  run any command in the Altium prefix, e.g.  wine winecfg   or   wine regedit
#   launcher [DIR] create "Altium Designer.app" in DIR (default ~/Applications)
#   reset         delete the Wine prefix (keeps the downloaded Wine)
#   uninstall     move WORK_ROOT (Wine, prefix, Altium, downloads) and the launcher to the Trash
#   help
#
# AD26_AMD_VIA_SPLIT=0 disables the default guarded Intel AMD/MoltenVK via mitigation.
# Every command writes logs to ./logs; logs/LATEST-summary.txt is the short version.
# Written for macOS's stock /bin/bash 3.2 (no bash-4 features).

set -u

# The public setting is mapped only by the verified AD26 launch route.
unset DXVK_AD26_VIA_SEMANTIC_SPLIT DXVK_AMD_MVK_DEPTH_TRANSITION_SPLIT

KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ "$(uname -s)" = Linux ]; then
    KIT_DIR="$(cd -P "$KIT_DIR" && pwd)" || exit 1
    exec bash "$KIT_DIR/tools/altium-wine-linux.sh" "$@"
fi
. "$KIT_DIR/tools/altium-prefix.sh"
. "$KIT_DIR/tools/ad26-schematic-profile.sh"
. "$KIT_DIR/tools/ad26-depth-transition-profile.sh"
. "$KIT_DIR/tools/ad26-webview2-watchdog.sh"
. "$KIT_DIR/tools/document-argv.sh"
ALTIUM_DIR="$(cd "$KIT_DIR/.." && pwd)"
LOG_DIR="$KIT_DIR/logs"
TS="$(date +%Y%m%d-%H%M%S)"

# ---- defaults (config.sh overrides) ---------------------------------------
WORK_ROOT="${ALTIUM_WINE_ROOT:-$HOME/AltiumWine}"
WINE_FLAVOR="staging"
WINE_VERSION="latest"
PINNED_WINE_VERSION="11.16"
WINDOWS_VERSION="win10"
WINETRICKS_VERBS="corefonts aptos pptfonts"
EXTRA_DLLOVERRIDES=""
IMAGE_SIZE="200g"
RETINA_MODE="auto"
WINEDEBUG_INSTALL="+timestamp,+pid,+tid,+seh,+loaddll,+process"
WINEDEBUG_RUN="+timestamp,+pid,+tid,+seh,+loaddll"
USE_PATCHED_WINE=0
DWM_COMPOSITION_OFF=0
ad26_external_via_off=0; [ "${AD26_AMD_VIA_SPLIT-}" != 0 ] || ad26_external_via_off=1
ad26_external_schematic_off=0; [ "${AD26_SCHEMATIC_IMPROVEMENTS-}" != 0 ] || ad26_external_schematic_off=1
ad26_external_arm_save_off=0; [ "${AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW-}" != 0 ] || ad26_external_arm_save_off=1
ad26_external_save_off=0; [ "${AD26_NATIVE_PCB_NEW_SAVE_REVIEW-}" != 0 ] || ad26_external_save_off=1
ad26_external_popup_off=0; [ "${AD26_OWNER_POPUPS_REVIEW-}" != 0 ] || ad26_external_popup_off=1
# shellcheck source=config.sh
[ -f "$KIT_DIR/config.sh" ] && . "$KIT_DIR/config.sh"
# Machine-specific settings (written by install.sh, kept across kit updates).
[ -f "$KIT_DIR/config.local.sh" ] && . "$KIT_DIR/config.local.sh"
[ "$ad26_external_via_off" != 1 ] || AD26_AMD_VIA_SPLIT=0
[ "$ad26_external_schematic_off" != 1 ] || AD26_SCHEMATIC_IMPROVEMENTS=0
[ "$ad26_external_popup_off" != 1 ] || AD26_OWNER_POPUPS_REVIEW=0
[ "$ad26_external_save_off" != 1 ] || AD26_NATIVE_PCB_NEW_SAVE_REVIEW=0
[ "$ad26_external_arm_save_off" != 1 ] || AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW=0
unset ad26_external_arm_save_off
unset ad26_external_save_off
unset ad26_external_popup_off
unset ad26_external_schematic_off
unset ad26_external_via_off
ad26_depth_transition_clear
WORK_ROOT="${ALTIUM_WINE_ROOT:-$WORK_ROOT}"

# The prefix lives in its own case-insensitive disk image (like a Windows drive), so Altium
# behaves the same whatever the Mac's drive is formatted as. The sparse image only takes
# the space it uses. An install from before the image keeps its prefix where it is.
IMAGE="$WORK_ROOT/altium-wine.sparsebundle"
VOLUME="$WORK_ROOT/volume"
if [ "${ALTIUM_WINE_FORCE_DISK_IMAGE:-0}" != 1 ] && [ -d "$WORK_ROOT/prefix/drive_c" ] && [ ! -d "$IMAGE" ]; then
    PREFIX="$WORK_ROOT/prefix"
else
    PREFIX="$VOLUME/prefix"
fi
WINE_ROOT="$WORK_ROOT/wine"
PATCHED_ROOT="$WORK_ROOT/wine-patched"
DL_DIR="$WORK_ROOT/downloads"
TOOLS_DIR="$WORK_ROOT/tools"
WINETRICKS="$TOOLS_DIR/winetricks"
GCENX_REPO="https://github.com/Gcenx/macOS_Wine_builds"

mkdir -p "$LOG_DIR" "$WORK_ROOT" "$DL_DIR" "$TOOLS_DIR"
SESSION_LOG="$LOG_DIR/$TS-session.log"
# Full transcript of everything this script prints (Wine's own output goes to per-run logs).
# tee ignores Ctrl+C so the script can still kill Wine and write the summary after an interrupt.
exec > >(trap '' INT; exec tee -a "$SESSION_LOG") 2>&1

# ---- output helpers --------------------------------------------------------
say()   { printf '\033[1;34m==>\033[0m [%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
warn()  { printf '\033[1;33mWARN:\033[0m %s\n' "$*"; }
die()   { printf '\033[1;31mERROR:\033[0m %s\n' "$*"; exit 1; }

ask_yes() {  # ask_yes "question" -> 0 if user typed y/yes
    local reply
    printf '%s [y/N] ' "$1"
    read -r reply || return 1
    case "$reply" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

volume_mounted() { mount | grep -qF " on $VOLUME ("; }

ensure_volume() {  # create (first run) and mount the disk image that holds the prefix
    [ "$PREFIX" = "$VOLUME/prefix" ] || return 0
    volume_mounted && return 0
    if [ ! -d "$IMAGE" ]; then
        say "Creating the Altium disk image (case-insensitive; grows as needed, up to $IMAGE_SIZE)"
        hdiutil create -quiet -size "$IMAGE_SIZE" -type SPARSEBUNDLE -fs HFS+ -volname AltiumWine "$IMAGE" \
            || die "Couldn't create the disk image $IMAGE"
    fi
    mkdir -p "$VOLUME"
    hdiutil attach -quiet "$IMAGE" -mountpoint "$VOLUME" -nobrowse -noverify -noautofsck -owners on \
        || die "Couldn't mount the disk image $IMAGE"
}

sha256_of() { shasum -a 256 "$1" | awk '{print $1}'; }

# ---- platform checks -------------------------------------------------------
is_intel_mac() {
    [ "$(uname -m)" = x86_64 ] && [ "$(sysctl -in hw.optional.arm64)" != 1 ]
}

check_platform() {
    [ "$(uname -s)" = "Darwin" ] || die "This script is for macOS."
    local apple_silicon
    apple_silicon="$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)"
    if [ "$apple_silicon" = "1" ]; then
        if ! arch -x86_64 /usr/bin/true 2>/dev/null; then
            warn "Rosetta 2 is not installed. Wine's x86 code needs it."
            if ask_yes "Install Rosetta 2 now? (runs Apple's installer and accepts its license)"; then
                softwareupdate --install-rosetta --agree-to-license || die "Rosetta install failed."
            else
                die "Rosetta 2 is required. Install it with: softwareupdate --install-rosetta"
            fi
        fi
    fi
    local free_gb
    free_gb="$(df -g "$HOME" | awk 'NR==2 {print $4}')"
    if [ -n "$free_gb" ] && [ "$free_gb" -lt 25 ] 2>/dev/null; then
        warn "Only ${free_gb} GB free in your home volume; Wine + Altium need ~20 GB."
    fi
}

# ---- Wine bundle -----------------------------------------------------------
find_wine_app() {  # find_wine_app DIR -> prints path of first Wine*.app with a wine binary
    local app
    for app in "$1"/Wine*.app; do
        [ -x "$app/Contents/Resources/wine/bin/wine" ] && { echo "$app"; return 0; }
    done
    return 1
}

select_wine() {  # sets WINE_APP / WINE / WINESERVER; returns 1 if nothing installed
    local app=""
    if [ "$USE_PATCHED_WINE" = "1" ]; then
        app="$(find_wine_app "$PATCHED_ROOT")" || return 1  # setup builds it
    else
        app="$(find_wine_app "$WINE_ROOT")" || return 1
    fi
    use_wine_app "$app"
}

use_wine_app() {
    local app="$1"
    WINE_APP="$app"
    WINE_BIN_DIR="$app/Contents/Resources/wine/bin"
    WINE="$WINE_BIN_DIR/wine"
    WINESERVER="$WINE_BIN_DIR/wineserver"
    export WINE WINESERVER
    export PATH="$WINE_BIN_DIR:$PATH"
    return 0
}

require_wine() { select_wine || die "Wine isn't installed yet. Run: bash \"$KIT_DIR/altium-wine.sh\" setup"; }

# Native Intel only, even when the x86_64 shell runs under Rosetta.
# -i suppresses unknown OIDs (normal on Intel), but nonzero status or
# unexpected/positive values fail closed without touching a RAM mount.
is_intel_mapping_host() {
    local arm translated
    [ "$(uname -m)" = x86_64 ] || return 1
    arm="$(/usr/sbin/sysctl -in hw.optional.arm64)" || return 1
    translated="$(/usr/sbin/sysctl -in sysctl.proc_translated)" || return 1
    case "$arm:$translated" in :|0:|:0|0:0) return 0 ;; *) return 1 ;; esac
}

wine_env() {  # wine_env WINEDEBUG_VALUE
    if ! is_intel_mapping_host; then unset ALTIUM_WINE_MAPPING_DIR; fi
    export WINEPREFIX="$PREFIX"
    export WINEDEBUG="${1:--all}"
    local ov="winemenubuilder.exe=d"
    [ -n "$EXTRA_DLLOVERRIDES" ] && ov="$ov;$EXTRA_DLLOVERRIDES"
    export WINEDLLOVERRIDES="$ov"
    if [ "$DWM_COMPOSITION_OFF" = "1" ]; then
        export WINE_DWM_COMPOSITION=0
    else
        unset WINE_DWM_COMPOSITION
    fi
}

known_sha256() {
    case "$1" in
        wine-staging-11.16-osx64.tar.xz) echo "cd68f230c773a761b8a0423a08c51fbe49e89b6e52246f3866898d259a4988c6" ;;
        wine-devel-11.16-osx64.tar.xz)   echo "6f9af818b7af6001aeed7818cb32bf0155598c5ea4e3b33380a03cf814e033cd" ;;
        *) echo "" ;;
    esac
}

resolve_latest_wine() {
    local url
    url="$(curl --proto '=https' -fsSIL -o /dev/null -w '%{url_effective}' "$GCENX_REPO/releases/latest" 2>/dev/null)"
    case "$url" in
        */tag/*) echo "${url##*/tag/}" ;;
        *) echo "" ;;
    esac
}

download_wine_version() {  # download_wine_version VERSION -> 0 on success, extracts into $WINE_ROOT
    local ver="$1"
    local asset="wine-${WINE_FLAVOR}-${ver}-osx64.tar.xz"
    # Preserve the local cache name and pinned checksums after the upstream rename.
    local url="$GCENX_REPO/releases/download/${ver}/${asset%-osx64.tar.xz}-macos-x64.tar.xz"
    local tarball="$DL_DIR/$asset"

    if [ ! -s "$tarball" ]; then
        say "Downloading $asset (~185 MB)"
        curl --proto '=https' -fL --progress-bar -o "$tarball.part" "$url" || { rm -f "$tarball.part"; warn "Download failed: $url"; return 1; }
        mv "$tarball.part" "$tarball"
    fi

    local want got
    want="$(known_sha256 "$asset")"
    got="$(sha256_of "$tarball")"
    echo "    sha256 $asset = $got"
    if [ -n "$want" ] && [ "$want" != "$got" ]; then
        rm -f "$tarball"
        warn "Checksum mismatch for $asset (expected $want, got $got). Deleted it."
        return 1
    fi

    say "Extracting Wine $WINE_FLAVOR $ver"
    local tmp="$WORK_ROOT/.extract-$TS"
    rm -rf "$tmp"; mkdir -p "$tmp"
    tar -xJf "$tarball" -C "$tmp" || { rm -rf "$tmp"; warn "Extraction failed."; return 1; }
    local app
    app="$(find_wine_app "$tmp")" || { rm -rf "$tmp"; warn "No Wine*.app inside $asset"; return 1; }
    rm -rf "$WINE_ROOT"; mkdir -p "$WINE_ROOT"
    mv "$app" "$WINE_ROOT/"
    rm -rf "$tmp"
    xattr -dr com.apple.quarantine "$WINE_ROOT" 2>/dev/null || true
    echo "$WINE_FLAVOR $ver" > "$WINE_ROOT/VERSION"
    return 0
}

ensure_wine() {  # ensure_wine [force]
    if [ "${1:-}" != "force" ] && find_wine_app "$WINE_ROOT" >/dev/null; then
        say "Using existing Wine: $(cat "$WINE_ROOT/VERSION" 2>/dev/null || echo unknown)"
        return 0
    fi
    local ver="$WINE_VERSION"
    if [ "$ver" = "latest" ]; then
        ver="$(resolve_latest_wine)"
        [ -n "$ver" ] || { warn "Couldn't resolve latest Gcenx release; using $PINNED_WINE_VERSION"; ver="$PINNED_WINE_VERSION"; }
    fi
    if ! download_wine_version "$ver"; then
        [ "$ver" = "$PINNED_WINE_VERSION" ] && die "Couldn't get Wine $ver."
        warn "Falling back to pinned Wine $PINNED_WINE_VERSION"
        download_wine_version "$PINNED_WINE_VERSION" || die "Couldn't get Wine $PINNED_WINE_VERSION either."
    fi
}

ensure_patched_wine() {  # build (or fetch) the patched bundle if USE_PATCHED_WINE=1 and it's missing
    [ "$USE_PATCHED_WINE" = "1" ] || return 0
    find_wine_app "$PATCHED_ROOT" >/dev/null && return 0
    # PATCHED_MODULES_DIR: prebuilt winemac.so/d2d1.dll/winhttp.dll (+ SHA256SUMS), skips the build
    say "No patched Wine yet; running build-patched-wine.sh"
    bash "$KIT_DIR/build-patched-wine.sh" ${PATCHED_MODULES_DIR:+--modules "$PATCHED_MODULES_DIR"} \
        || die "build-patched-wine.sh failed; see logs/LATEST-summary.txt"
}

prefix_server_running() {
    # A Wine server keeps its prefix directory open.
    /usr/sbin/lsof -a -u "$UID" -c wineserver -t "$PREFIX" >/dev/null 2>&1
}

run_bounded() {  # run_bounded SECONDS CMD [ARGS...]: CMD's status, or 124 once SECONDS pass
    local limit=$(($1 * 5)) pid t=0
    shift
    "$@" &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$t" -ge "$limit" ]; then
            kill -KILL "$pid" 2>/dev/null
            wait "$pid" 2>/dev/null
            return 124
        fi
        sleep 0.2
        t=$((t + 1))
    done
    wait "$pid"
}

prefix_tasks() {
    # A Wine whose server was killed can leave tasklist waiting forever.
    run_bounded 30 env WINEPREFIX="$PREFIX" WINEDEBUG=-all "$WINE" tasklist /fo csv /nh </dev/null 2>/dev/null
}

# Every process of this installation's Wine, found without asking Wine: its wineserver,
# and each process that works inside the prefix and runs this installation's Wine.
# Wine clients outlive a killed wineserver, frozen, so they have to be found this way.
prefix_pids() {
    local prefix root candidates named
    prefix="$(cd "$PREFIX" 2>/dev/null && pwd -P)" || return 0
    root="$(cd "$WORK_ROOT" 2>/dev/null && pwd -P)" || return 0
    # lsof needs about a second for all of the user's processes. Wine clients are named
    # after their Windows program (no leading slash) or still after the Wine loader.
    named="$(ps -U "$UID" -xo pid=,comm= | awk '
        { p = $1; sub(/^ *[0-9]+ /, "") } !/^\// || tolower($0) ~ /wine|altium/ { print p }' | paste -sd, -)"
    candidates="$(
        {
            /usr/sbin/lsof -a -u "$UID" -c wineserver -t "$PREFIX" 2>/dev/null
            /usr/sbin/lsof -a -p "$named" -d cwd -F pn 2>/dev/null | awk -v d="$prefix" '
                /^p/ { p = substr($0, 2) }
                /^n/ { n = substr($0, 2); if (n == d || index(n, d "/") == 1) print p }'
        } | grep -vx "$$" | sort -un | paste -sd, -
    )"
    [ -n "$candidates" ] || return 0
    /usr/sbin/lsof -a -p "$candidates" -d txt -F pn 2>/dev/null | awk -v r="$root/" '
        /^p/ { p = substr($0, 2) }
        /^n/ && index(substr($0, 2), r) == 1 && !(p in seen) { seen[p] = 1; print p }'
}

stop_prefix_processes() {  # stop_prefix_processes [quiet]: end every Wine process of this prefix
    local pids t=0
    pids="$(prefix_pids)"
    [ -n "$pids" ] || return 0
    [ "${1:-}" = quiet ] || say "Stopping the Wine processes left in the Altium prefix"
    # A live wineserver ends its clients itself; frozen ones only go with SIGKILL.
    if prefix_server_running && select_wine; then
        run_bounded 10 env WINEPREFIX="$PREFIX" "$WINESERVER" -k >/dev/null 2>&1
        while pids="$(prefix_pids)" && [ -n "$pids" ] && [ "$t" -lt 5 ]; do
            sleep 1
            t=$((t + 1))
        done
    fi
    [ -n "$pids" ] || return 0
    # shellcheck disable=SC2086
    kill -KILL $pids 2>/dev/null
    sleep 1
    pids="$(prefix_pids)"
    [ -z "$pids" ] || warn "Couldn't stop these Wine processes: $(printf '%s ' $pids)"
}

# Only processes in this prefix count.
altium_running() (
    local tasks pattern='(x2|dxp|installer|altiumdesigner[^"\\]*setup[^"\\]*)\.exe'
    if ! prefix_server_running; then
        # Clients of a killed wineserver are frozen, not running.
        return 1
    fi
    if ! select_wine || ! tasks="$(prefix_tasks)"; then
        # Wine isn't answering. Keep setup from replacing a runtime an editor still uses.
        local p
        for p in $(prefix_pids); do
            ps -o comm= -p "$p" 2>/dev/null
        done | grep -qiE "(^|\\\\)$pattern\$"
        return
    fi
    printf '%s\n' "$tasks" | grep -qiE "^\"$pattern\","
)

stop_idle_editor_prefix() {
    if ! prefix_server_running; then
        # Processes frozen by a killed wineserver would hold Altium's files.
        stop_prefix_processes
        return 0
    fi
    local tasks
    if ! select_wine || ! tasks="$(prefix_tasks)"; then
        warn "Wine in the Altium prefix isn't answering."
        stop_prefix_processes
        return 0
    fi
    [ -n "$tasks" ] || return 0
    # Leave the prefix running when it contains another editor, an installer,
    # or an independently opened tool such as regedit.
    local background='^"(services|winedevice|svchost|plugplay|rpcss|explorer|conhost|start|tasklist|microsoftedgeupdate|altiumms|altium-ui-ready|ad26-models-loader|cefsharp\.browsersubprocess|msedgewebview2|winedbg)\.exe",'
    if printf '%s\n' "$tasks" | grep -qiEv "$background"; then
        return 0
    fi
    say "Stopping leftover Wine services in the Altium prefix"
    stop_prefix_processes quiet
}

run_lock_holders() {  # launchers still holding the Altium run lock, other than this one
    /usr/sbin/lsof -t "$WORK_ROOT/.altium-run.lock" 2>/dev/null | grep -vx "$$"
}

force_quit_altium() {
    touch "$WORK_ROOT/.altium-stopped"
    stop_prefix_processes
    # A launcher still waiting on the old session finishes once Altium is gone.
    local holders t=0
    while holders="$(run_lock_holders)" && [ -n "$holders" ] && [ "$t" -lt 30 ]; do
        sleep 0.5
        t=$((t + 1))
    done
    if [ -n "$holders" ]; then
        # shellcheck disable=SC2086
        kill -KILL $holders 2>/dev/null
    fi
}

# From the Altium app only: say why nothing opens, and offer a way out of a frozen session.
offer_force_quit() {  # offer_force_quit MESSAGE; succeeds once Altium was force quit
    [ "${ALTIUM_WINE_LAUNCHER:-0}" = 1 ] || return 1
    local answer
    answer="$(/usr/bin/osascript \
        -e 'on run argv' \
        -e 'display dialog (item 1 of argv) with title "Altium Designer" buttons {"Force Quit and Reopen", "OK"} default button "OK" with icon caution' \
        -e 'end run' \
        "$1 If it isn't responding, force quit it and open it again. Unsaved changes will be lost." 2>/dev/null)" ||
        return 1
    case "$answer" in *"Force Quit"*) ;; *) return 1 ;; esac
    say "Force quitting Altium Designer at the user's request"
    force_quit_altium
}

# ---- prefix ----------------------------------------------------------------
write_base_reg() {
    local f="$PREFIX/drive_c/altium-kit-base.reg"
    cat > "$f" <<'EOF'
Windows Registry Editor Version 5.00

[HKEY_CURRENT_USER\Software\Wine\WineDbg]
"ShowCrashDialog"=dword:00000000

[HKEY_CURRENT_USER\Software\Wine\DllOverrides]
"winemenubuilder.exe"=""

[HKEY_CURRENT_USER\Control Panel\Desktop]
"FontSmoothing"="2"
"FontSmoothingType"=dword:00000002
"FontSmoothingGamma"=dword:00000578
"FontSmoothingOrientation"=dword:00000001
EOF
    echo 'C:\altium-kit-base.reg'
}

apply_registry() {  # imports base reg + optional wine-kit/extra.reg
    local log="$1"
    local winpath
    winpath="$(write_base_reg)"
    "$WINE" regedit /S "$winpath" >> "$log" 2>&1
    if [ -f "$KIT_DIR/extra.reg" ]; then
        cp "$KIT_DIR/extra.reg" "$PREFIX/drive_c/altium-kit-extra.reg"
        "$WINE" regedit /S 'C:\altium-kit-extra.reg' >> "$log" 2>&1
        say "Imported extra.reg"
        # extra.reg sets Retina mode and WPF software rendering; `run` matches both again.
        rm -f "$PREFIX/.altium-kit-display" "$PREFIX/.altium-kit-wpf"
    fi
}

# DXVK-macOS (zlib license, github.com/Gcenx/DXVK-macOS): D3D11 over Vulkan/MoltenVK. Altium's
# editors need D3D11 feature level 11, which Wine's own wined3d can't provide on macOS.
DXVK_TAG="v1.10.3-20230507-repack"
DXVK_ASSET="dxvk-macOS-async-v1.10.3-20230507-repack.tar.gz"
DXVK_SHA256="acd1520ad105d8ef124a09c8e11a259a5dc8bdc565ad18e0e52693f9807b2477"
DXVK_DIR="$DL_DIR/dxvk-macos/${DXVK_ASSET%.tar.gz}/x64"

ensure_dxvk() {
    [ -f "$DXVK_DIR/d3d11.dll" ] && [ -f "$DXVK_DIR/d3d10core.dll" ] && return 0
    local tarball="$DL_DIR/$DXVK_ASSET"
    if [ ! -s "$tarball" ]; then
        say "Downloading $DXVK_ASSET (~4 MB)"
        curl --proto '=https' -fL --progress-bar -o "$tarball.part" "https://github.com/Gcenx/DXVK-macOS/releases/download/$DXVK_TAG/$DXVK_ASSET" \
            && mv "$tarball.part" "$tarball" || { rm -f "$tarball.part"; die "DXVK download failed."; }
    fi
    [ "$(sha256_of "$tarball")" = "$DXVK_SHA256" ] || { rm -f "$tarball"; die "DXVK checksum mismatch; deleted the download, try again."; }
    mkdir -p "$DL_DIR/dxvk-macos"
    tar -xzf "$tarball" -C "$DL_DIR/dxvk-macos" || die "DXVK extract failed."
    [ -f "$DXVK_DIR/d3d11.dll" ] || die "DXVK archive layout changed: no $DXVK_DIR/d3d11.dll"
}

display_scale() {  # the main display's backing scale factor (1 = standard, 2 = Retina)
    osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.mainScreen.backingScaleFactor' 2>/dev/null
}

apply_display_scale() {  # match the main display: 2x drawing on Retina, antialiased text on 1x
    local want="$RETINA_MODE" dpi
    if [ "$want" = auto ]; then
        case "$(display_scale)" in
            1|1.0) want=n ;;
            2|2.0|3|3.0) want=y ;;
            *) return 0 ;;  # unknown: keep extra.reg's setting
        esac
    fi
    case "$want" in y) dpi=192 ;; n) dpi=96 ;; *) return 0 ;; esac
    # On a standard display Retina mode draws everything at 2x and scales it down (blurry
    # text, misplaced partial redraws). Instead, patch 0038 lets Direct2D antialias small text.
    if [ "$want" = n ]; then export WINE_D2D_TEXT_AA=1; else unset WINE_D2D_TEXT_AA; fi
    [ "$(cat "$PREFIX/.altium-kit-display" 2>/dev/null)" = "$want" ] && return 0
    WINEPREFIX="$PREFIX" "$WINE" reg add 'HKCU\Software\Wine\Mac Driver' /v RetinaMode /d "$want" /f >/dev/null 2>&1 \
        && WINEPREFIX="$PREFIX" "$WINE" reg add 'HKCU\Control Panel\Desktop' /v LogPixels /t REG_DWORD /d "$dpi" /f >/dev/null 2>&1 \
        && echo "$want" > "$PREFIX/.altium-kit-display" \
        && say "Display: Retina mode $want ($dpi DPI)"
}

# WPF draws Altium's dialogs, several panels and the multi-board schematic. In software the
# multi-board schematic moves at about one frame per second. Hardware rendering needs patches
# 0063 to 0065, and other programs in the prefix (Altium 17) keep software rendering.
apply_wpf_rendering() {  # apply_wpf_rendering EXE
    local want="${AD26_WPF_HARDWARE:-auto}" wine_lib value module
    wine_lib="$(dirname "$WINE_BIN_DIR")/lib/wine"
    if [ "$want" = auto ]; then
        want=1
    fi
    case "$1" in *X2.EXE|*x2.exe) ;; *) want=0 ;; esac
    for module in x86_64-windows/wined3d.dll x86_64-unix/winemac.so x86_64-unix/win32u.so; do
        [ "$want" = 1 ] || break
        LC_ALL=C grep -aFq ALTIUM_WPF_HARDWARE "$wine_lib/$module" && continue
        warn "This Wine build lacks the WPF rendering fixes. Using software rendering for WPF windows."
        want=0
    done
    if [ "$want" = 1 ]; then
        export ALTIUM_WPF_HARDWARE=1
        value=0
    else
        want=0
        unset ALTIUM_WPF_HARDWARE
        value=1
    fi
    [ "$(cat "$PREFIX/.altium-kit-wpf" 2>/dev/null)" = "$want" ] && return 0
    WINEPREFIX="$PREFIX" "$WINE" reg add 'HKCU\Software\Microsoft\Avalon.Graphics' /v DisableHWAcceleration /t REG_DWORD /d "$value" /f >/dev/null 2>&1 \
        && echo "$want" > "$PREFIX/.altium-kit-wpf" \
        && say "WPF hardware rendering: $want"
}

install_dxvk() {  # copy d3d11/d3d10core next to X2.EXE (extra.reg limits the native override to X2.EXE)
    local ad="$1" source bundled="$KIT_DIR/renderers/ad26-dxvk-intel"
    source="${AD26_DXVK_DIR:-}"
    if [ -z "$source" ]; then
        if is_intel_mac && [ -d "$bundled" ]; then
            source="$bundled"
        else
            ensure_dxvk
            source="$DXVK_DIR"
        fi
    fi
    # Both DLLs share the rebuilt DXVK context ABI. Stage and verify the pair
    # before replacing either; persistent journal refuses interrupted updates.
    /bin/bash "$KIT_DIR/tools/install-ad26-dxvk-pair.sh" "$source" "$ad" \
        || die "Could not safely install the DXVK renderer pair; see the error above."
}

cmd_setup() {
    check_platform
    altium_running && die "Altium (or its installer) is running in this prefix. Close it, then run setup again."
    local force=""
    [ "${1:-}" = "--force-wine" ] && force="force"
    ensure_wine "$force"
    ensure_patched_wine
    require_wine
    wine_env "-all"
    local log="$LOG_DIR/$TS-setup.log"
    say "Wine: $("$WINE" --version 2>&1)  ($WINE_APP)"

    if [ ! -f "$PREFIX/system.reg" ]; then
        # wineboot crashed creating a prefix under a ~160-character path (fine at ~20).
        [ ${#PREFIX} -le 80 ] || die "Prefix path is too long for Wine (${#PREFIX} chars): $PREFIX. Use a shorter ALTIUM_WINE_ROOT."
        say "Creating Wine prefix at $PREFIX (first run takes a minute or two)"
        WINEDEBUG="err+all" "$WINE" wineboot --init >> "$log" 2>&1
        "$WINESERVER" -w
        [ -f "$PREFIX/system.reg" ] || die "Prefix creation failed; see $log"
    else
        # Background services (e.g. Microsoft Edge's updater, installed with WebView2) keep the
        # prefix busy forever, so wineserver -w below would never return. Stop them first,
        # but never underneath a running Altium or installer.
        "$WINESERVER" -k 2>/dev/null; sleep 2
        say "Prefix exists; refreshing it for this Wine version"
        "$WINE" wineboot -u >> "$log" 2>&1
        "$WINESERVER" -w
    fi

    say "Setting Windows version: $WINDOWS_VERSION"
    "$WINE" winecfg -v "$WINDOWS_VERSION" >> "$log" 2>&1
    "$WINE" reg add 'HKCU\Software\Wine' /v Version /t REG_SZ /d "$WINDOWS_VERSION" /f >> "$log" 2>&1
    apply_registry "$log"
    "$WINESERVER" -w
    echo "$(cat "$WINE_ROOT/VERSION" 2>/dev/null) $WINDOWS_VERSION $(date)" > "$PREFIX/.altium-kit-setup"
    say "Setup done."
}

ensure_setup() {
    if ! select_wine || [ ! -f "$PREFIX/.altium-kit-setup" ]; then
        cmd_setup
    fi
    require_wine
}

# ---- winetricks ------------------------------------------------------------
ensure_winetricks() {
    if [ ! -x "$WINETRICKS" ] || [ -n "$(find "$WINETRICKS" -mtime +14 2>/dev/null)" ]; then
        say "Fetching winetricks"
        curl --proto '=https' -fsSL -o "$WINETRICKS.part" "https://raw.githubusercontent.com/Winetricks/winetricks/master/src/winetricks" \
            && mv "$WINETRICKS.part" "$WINETRICKS" && chmod +x "$WINETRICKS" \
            || { rm -f "$WINETRICKS.part"; [ -x "$WINETRICKS" ] || die "Couldn't download winetricks."; }
    fi
}

ensure_cabextract() {  # winetricks needs cabextract; it comes from MacPorts
    export PATH="/opt/local/bin:$PATH"
    command -v cabextract >/dev/null 2>&1 && return 0
    # shellcheck source=tools/macports.sh
    . "$KIT_DIR/tools/macports.sh"
    say "Installing cabextract with MacPorts (winetricks needs it)"
    macports_install cabextract >> "$LOG_DIR/$TS-macports.log" 2>&1 \
        || { warn "MacPorts couldn't install cabextract; see $LOG_DIR/$TS-macports.log"; return 1; }
    command -v cabextract >/dev/null 2>&1
}

cmd_deps() {
    local verb verbs="${*:-$WINETRICKS_VERBS}" installed="$PREFIX/.altium-kit-deps"
    local args=() pending=()
    for verb in $verbs; do
        if [ "$#" -eq 0 ] && [ -f "$installed" ] && awk -v verb="$verb" '
            { for (i = 1; i <= NF; i++) if ($i == verb) found = 1 }
            END { exit !found }
        ' "$installed"; then
            continue
        fi
        pending+=("$verb")
        case "$verb" in
            aptos) args+=("$KIT_DIR/tools/aptos.verb") ;;
            *)     args+=("$verb") ;;
        esac
    done
    [ "${#args[@]}" -gt 0 ] || return 0

    ensure_setup
    ensure_winetricks
    if ! ensure_cabextract; then
        warn "cabextract isn't available; skipping winetricks (${pending[*]})."
        warn "Run setup again to retry installing it with MacPorts (https://www.macports.org)."
        return 0
    fi
    wine_env "err+all"
    local log="$LOG_DIR/$TS-winetricks.log"
    say "winetricks: ${pending[*]}  (log: logs/$(basename "$log"))"
    WINE="$WINE" WINESERVER="$WINESERVER" sh "$WINETRICKS" -q --unattended "${args[@]}" >> "$log" 2>&1
    local rc=$?
    "$WINESERVER" -w
    if [ $rc -eq 0 ]; then
        printf '%s\n' "${pending[@]}" >> "$installed"
        say "winetricks finished."
    else
        warn "winetricks exited with $rc; see $log"
    fi
    return $rc
}

# ---- logged launches -------------------------------------------------------
section() { printf '\n----- %s -----\n' "$1"; }

normalize() {  # strip +timestamp/+pid/+tid prefixes and volatile hex so identical lines dedupe
    # (GUIDs are left intact: the hex-run rule skips anything next to '-', '{' or '}')
    sed -E 's/^[0-9]+\.[0-9]+://; s/^[0-9a-f]{4,8}:[0-9a-f]{4,8}://; s/0x[0-9a-fA-F]+/0x_/g; s/(^|[^-{0-9a-fA-F])[0-9a-fA-F]{8,16}([^-}0-9a-fA-F]|$)/\1_\2/g'
}

summarize() {  # summarize LOG LABEL RC START_EPOCH
    local log="$1" label="$2" rc="$3" start="$4"
    local sum="${log%.log}.summary.txt"
    {
        echo "label:     $label"
        echo "exit code: $rc"
        echo "duration:  $(( $(date +%s) - start ))s"
        echo "wine:      $("$WINE" --version 2>/dev/null)  [$WINE_APP]"
        echo "macOS:     $(sw_vers -productVersion 2>/dev/null) ($(uname -m)), $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
        echo "WINEDEBUG: ${WINEDEBUG:-}"
        echo "overrides: ${WINEDLLOVERRIDES:-}   WINE_DWM_COMPOSITION=${WINE_DWM_COMPOSITION:-unset}"
        echo "log:       $(basename "$log")  ($(wc -l < "$log" | tr -d ' ') lines, $(du -h "$log" | cut -f1))"

        section "Crashes / unhandled exceptions / backtraces"
        grep -n -E -A30 'Unhandled exception|Unhandled page fault|Backtrace:|Assertion .* failed|wine: failed to start|err:seh:|err:virtual:' "$log" | head -250

        section "Exception codes seen (+seh)   [0eedfade=Delphi  e0434352=.NET  e06d7363=C++  c0000005=AV]"
        grep -o -E 'code=[0-9a-fA-F]{8}' "$log" | sort | uniq -c | sort -rn | head -20

        section "Processes started"
        grep -E 'CreateProcessInternalW|wine: failed to start|ShellExecute' "$log" | normalize | sed -E 's/^.*CreateProcessInternalW //' | head -80

        section "DLL load problems"
        grep -E 'err:module|not found|could not load|import_dll|Library .* which is needed' "$log" | normalize | sort | uniq -c | sort -rn | head -50

        section "Top err: lines"
        grep -E 'err:' "$log" | normalize | sort | uniq -c | sort -rn | head -60

        section "Top fixme: lines"
        grep -E 'fixme:' "$log" | normalize | sort | uniq -c | sort -rn | head -60

        section "Unimplemented functions"
        grep -E 'unimplemented function|Call from .* to unimplemented' "$log" | normalize | sort -u | head -40

        section "Native (non-Wine) DLLs loaded"
        grep -E 'trace:loaddll' "$log" | grep -E ': native' | sed -E 's/.*Loaded L"([^"]*)".*/\1/' | sort -u | head -200

        section "State after run"
        [ -f "$LOG_DIR/$TS-state.txt" ] && cat "$LOG_DIR/$TS-state.txt"

        section "Last 100 log lines"
        tail -n 100 "$log"
    } > "$sum" 2>&1
    cp "$sum" "$LOG_DIR/LATEST-summary.txt"
    say "Summary: logs/$(basename "$sum")  (also logs/LATEST-summary.txt)"
}

collect_app_logs() {  # copy log files written during the run (outside Program Files)
    local marker="$1" dest="$LOG_DIR/$TS-app-logs"
    local base="$PREFIX/drive_c"
    mkdir -p "$dest"
    find "$base/users" "$base/ProgramData" "$base/windows/temp" -type f -newer "$marker" \
        \( -iname '*.log' -o -iname '*.err' -o -iname '*install*.txt' -o -iname '*.dmp' \) -size -20M 2>/dev/null |
    while IFS= read -r f; do
        local rel="${f#"$base"/}"
        mkdir -p "$dest/$(dirname "$rel")"
        cp "$f" "$dest/$rel"
    done
    if [ -z "$(ls -A "$dest" 2>/dev/null)" ]; then rmdir "$dest"; else say "Copied app logs to logs/$(basename "$dest")"; fi
}

snapshot_state() {
    local out="$LOG_DIR/$TS-state.txt" pf="$PREFIX/drive_c/Program Files/Altium"
    {
        echo "== $pf"
        if [ -d "$pf" ]; then ls -la "$pf"; du -sh "$pf"/* 2>/dev/null; else echo "(missing)"; fi
        echo "== X2.EXE locations"
        find "$PREFIX/drive_c" -maxdepth 5 -iname 'X2.EXE' 2>/dev/null
        echo "== ProgramData/Altium"
        ls -la "$PREFIX/drive_c/ProgramData/Altium" 2>/dev/null || echo "(missing)"
        if [ "${1:-}" != altium ]; then
            local key
            for key in 'HKLM\Software\Altium' 'HKLM\Software\WOW6432Node\Altium' 'HKCU\Software\Altium'; do
                echo "== reg query $key"
                WINEDEBUG=-all "$WINE" reg query "$key" /s 2>&1 | head -150
            done
        fi
    } > "$out" 2>&1
}

INTERRUPTED=0
windows_process_running() {  # windows_process_running EXE: a Windows program of that name is running
    local name
    name="$(printf '%s' "$1" | sed 's/[.[\*^$]/\\&/g')"
    pgrep -if "^([a-z]:.*\\\\)?${name}( |\$)" >/dev/null 2>&1
}

launch_logged() {  # launch_logged LABEL WORKDIR EXE [ARGS...]
    local label="$1" workdir="$2"
    shift 2
    local exe_name
    exe_name="$(basename "$1")"
    exe_name="${exe_name##*\\}"
    local log="$LOG_DIR/$TS-$label.log"
    local marker="$WORK_ROOT/.marker-$TS"
    touch "$marker"
    local start
    start="$(date +%s)"
    {
        echo "# $label  $(date)"
        echo "# cmd: wine $*"
        echo "# cwd: $workdir"
        echo "# WINEDEBUG=$WINEDEBUG  WINEDLLOVERRIDES=$WINEDLLOVERRIDES"
    } > "$log"
    say "Running: $* (log: logs/$(basename "$log"))"

    INTERRUPTED=0
    trap 'INTERRUPTED=1' INT
    [ "$label" != altium ] || trap 'INTERRUPTED=1' TERM
    (
        cd "$workdir" || exit 1
        if [ -n "${metal_init:-}" ]; then
            export DYLD_INSERT_LIBRARIES="$metal_init${DYLD_INSERT_LIBRARIES:+:$DYLD_INSERT_LIBRARIES}"
        fi
        if [ "$label" = altium ] && [ -n "$EDITOR_ARGV0" ]; then
            export VK_DRIVER_FILES="${VK_DRIVER_FILES:-$WORK_ROOT/runtimes.noindex/MoltenVK_icd.json}"
            exec -a "$EDITOR_ARGV0" "$EDITOR_LOADER" "$@"
        fi
        [ "$label" != altium ] || [ -z "$EDITOR_LOADER" ] || exec "$EDITOR_LOADER" "$@"
        exec "$WINE" "$@"
    ) >> "$log" 2>&1 &
    local pid=$! watchdog_pid=""
    case "$label:$exe_name" in
        altium:[xX]2.[eE][xX][eE])
            if [ "${KILL_WEBVIEW2:-1}" = 1 ]; then
                # Keep even a blocked watchdog from retaining the launcher tee pipe.
                webview2_watchdog "$pid" >> "$log" 2>&1 &
                watchdog_pid=$!
            fi ;;
    esac
    local n=0 server_seen=0 server_gone=0
    while kill -0 "$pid" 2>/dev/null; do
        sleep 2
        n=$((n + 2))
        [ "$INTERRUPTED" = "1" ] && break
        # Altium's clients freeze when its wineserver dies (killed in Activity Monitor,
        # for example), so the editor would never exit. End them all.
        if [ "$label" = altium ] && [ $((n % 4)) -eq 0 ]; then
            if prefix_server_running; then
                server_seen=1
                server_gone=0
            elif [ "$server_seen" = 1 ]; then
                server_gone=$((server_gone + 1))
                if [ "$server_gone" -ge 2 ]; then
                    warn "Wine stopped under Altium. Closing the processes it left behind."
                    stop_prefix_processes quiet
                fi
            fi
        fi
        if [ $((n % 30)) -eq 0 ]; then
            local last
            last="$(tail -n 3000 "$log" 2>/dev/null | grep -E 'err:|Unhandled' | tail -n 1 | normalize | cut -c1-150)"
            printf '   ... %ss elapsed, log %s%s\n' "$n" "$(du -h "$log" | cut -f1 | tr -d ' ')" "${last:+, last error: $last}"
        fi
    done
    if [ -n "$watchdog_pid" ]; then
        webview2_watchdog_stop "$watchdog_pid"
    fi
    local rc=0
    if [ "$INTERRUPTED" != "1" ]; then
        wait "$pid"; rc=$?
        local t=0
        if [ "$label" = installer ] || [ "$label" = online-installer ]; then
            # Wait for the installer's own processes only. Altium itself, started from the
            # installer's last page, keeps running and mustn't hold up setup.
            say "Process exited with code $rc; waiting up to 15 min for the installer to close (Ctrl+C to stop)"
            while windows_process_running "$exe_name" && [ $t -lt 900 ] && [ "$INTERRUPTED" != "1" ]; do
                sleep 1; t=$((t + 1))
            done
        else
            say "Altium exited with code $rc"
            if [ "$rc" -ge 128 ]; then
                # Killed (Activity Monitor, for example): its helpers have nobody to answer.
                stop_prefix_processes
            else
                stop_idle_editor_prefix
            fi
        fi
    fi
    if [ "$INTERRUPTED" = "1" ]; then
        [ $rc -eq 0 ] && rc=130
        if [ "$label" = altium ]; then
            warn "Interrupted. Stopping Altium and its Wine processes."
            kill -TERM "$pid" 2>/dev/null
            stop_prefix_processes quiet
            wait "$pid" 2>/dev/null
        else
            warn "Interrupted. Killing Wine processes in the prefix."
            "$WINESERVER" -k 2>/dev/null
            wait "$pid" 2>/dev/null
        fi
    fi
    trap - INT
    [ "$label" != altium ] || trap - TERM
    # The online installer can record its sign-in token in its own log.
    if [ "$label" != online-installer ]; then
        collect_app_logs "$marker"
        snapshot_state "$label"
    fi
    summarize "$log" "$label" "$rc" "$start"
    rm -f "$marker"
    return $rc
}

print_installer_tips() {
    cat <<'EOF'

  While the Altium installer runs:
   * License Agreement page -> click "Advanced Settings" -> untick "Unified Sign In".
     (Browser-based sign-in can't hand the result back to Wine; use the in-installer login.)
   * If the installer goes blurry/grey and stops responding, a dialog is probably behind it.
     Use Mission Control (F3 or swipe up) or the "Window" menu in the menu bar to bring it up.
   * If it's truly stuck: open a 2nd Terminal and run
         bash "<kit>/altium-wine.sh" hang-dump
     then come back here and press Ctrl+C.
   * Logs are summarized automatically when it exits.

EOF
}

cmd_install() {  # cmd_install [DIR | DIR/setup.exe]
    local dir="${1:-$ALTIUM_DIR}" exe="" helper windows_exe
    case "$dir" in
        *.exe|*.Exe|*.EXE) exe="$(basename "$dir")"; dir="$(dirname "$dir")" ;;
    esac
    if [ -z "$exe" ]; then
        # Installer.Exe (Altium 18 and later) or AltiumDesigner<N>Setup.exe (older offline setups)
        exe="$(cd "$dir" 2>/dev/null && ls Installer.Exe AltiumDesigner*Setup.exe 2>/dev/null | head -n 1)"
    fi
    [ -n "$exe" ] && [ -f "$dir/$exe" ] || die "Pass the Altium online setup .exe or the unzipped offline setup folder."
    ensure_setup
    case "$(printf '%s' "$exe" | tr '[:upper:]' '[:lower:]')" in
        altiumdesignersetup*.exe)
            helper="$WINE_BIN_DIR/altium-browser-launch.exe"
            [ -f "$helper" ] || helper="$KIT_DIR/tools/altium-browser-launch.exe"
            [ -f "$helper" ] || die "The online installer needs a kit with the browser helper. Rebuild with build-patched-wine.sh or use a release that includes it."
            wine_env "-all"
            dir="$(cd "$dir" && pwd -P)" || die "Can't open the installer folder."
            windows_exe="$("$WINE" winepath -w "$dir/$exe")" || die "Can't translate the online installer path."
            say "Leave Unified Sign In enabled and continue in your Mac's default browser."
            launch_logged online-installer "$dir" "$helper" --setup-online "$windows_exe"
            return $?
            ;;
    esac
    wine_env "$WINEDEBUG_INSTALL"
    print_installer_tips | sed "s#<kit>#$KIT_DIR#"
    launch_logged installer "$dir" "$exe"
}

select_ad26_dxmt() {
    local app source destination temporary
    [ "$(uname -m)" = x86_64 ] && [ "$(sysctl -in hw.optional.arm64)" != 1 ] \
        || die "The packaged AD26 DXMT renderer requires an Intel Mac."
    app="$(find_wine_app "$PATCHED_ROOT/dxmt")" \
        || die "The DXMT runtime is missing. Install a release with DXMT modules or set AD26_RENDERER=dxvk."
    local bin="$app/Contents/Resources/wine/bin"
    source="$bin/../lib/wine/x86_64-windows/winemetal.dll"
    metal_init="$bin/metal-init.dylib"
    [ -s "$source" ] && [ -s "$metal_init" ] || die "The DXMT runtime is incomplete."

    # DXMT's PE module uses the Wine builtin loader and must exist in system32.
    destination="$PREFIX/drive_c/windows/system32/winemetal.dll"
    if ! cmp -s "$source" "$destination"; then
        [ ! -e "$destination" ] && [ ! -L "$destination" ] \
            || die "The prefix already has a different winemetal.dll. Select DXVK or remove that DLL before trying DXMT."
        temporary="$(mktemp "$destination.XXXXXXXX")" || die "Couldn't stage winemetal.dll"
        if ! install -m 644 "$source" "$temporary"; then
            rm -f "$temporary"
            die "Couldn't copy winemetal.dll"
        fi
        mv -n "$temporary" "$destination"
        rm -f "$temporary"
        cmp -s "$source" "$destination" || die "Couldn't install winemetal.dll"
    fi

    use_wine_app "$app"
    EXTRA_DLLOVERRIDES="${EXTRA_DLLOVERRIDES:+$EXTRA_DLLOVERRIDES;}d3d11,d3d10core,dxgi,winemetal=b"
    export DXMT_SHADER_CACHE=0
    # Preserve transparent GDI controls drawn over the accelerated PCB view.
    export WINE_MAC_GDI_READBACK="${WINE_MAC_GDI_READBACK:-1}"
    export WINE_MAC_CLIENT_PRESENT_HANDOFF="${WINE_MAC_CLIENT_PRESENT_HANDOFF:-1}"
    say "Using DXMT for Altium Designer 26"
}

configure_ram_mappings() {
    # Apple Silicon always uses the ordinary filesystem backing directory.
    if ! is_intel_mapping_host; then
        unset ALTIUM_WINE_MAPPING_DIR
        return 0
    fi
    [ "${AD_RAM_MAPPINGS:-${AD26_RAM_MAPPINGS:-1}}" = "1" ] &&
        [ -z "${ALTIUM_WINE_MAPPING_DIR:-}" ] || return 0
    if ! LC_ALL=C grep -aFq 'ALTIUM_WINE_MAPPING_DIR' "$WINESERVER"; then
        warn "RAM mappings require a wineserver built with patch 0048. Using the normal mapping directory."
        return 0
    fi

    local mapping_dir
    if /usr/bin/xcode-select -p >/dev/null 2>&1 &&
       mapping_dir="$(/usr/bin/python3 "$KIT_DIR/tools/ram-mappings.py")"; then
        export ALTIUM_WINE_MAPPING_DIR="$mapping_dir"
        say "RAM-backed temporary Wine mappings configured for the next wineserver start"
    else
        warn "RAM mappings unavailable, using the normal Wine mapping directory"
    fi
}

configure_ad26_browser() {
    [ "${AD26_CEF_FALLBACK:-1}" = "1" ] || return 0

    local profile helper="$WINE_BIN_DIR/altium-ui-ready.exe"
    profile="$(find_ad26_profile "$1")"
    [ -n "$profile" ] || return 0
    [ -x "$helper" ] || helper="$TOOLS_DIR/altium-ui-ready.exe"
    WINEDEBUG=-all "$WINE" "$helper" --seed-ad26-browser "$profile" </dev/null 2>/dev/null ||
        warn "Couldn't set the browser default. To use CefSharp, turn off System.UseWebView2 in Altium's Advanced Settings."
}

# Prepare a board's embedded 3D models on all cores (tools/ad26-models.c). The loader waits
# for X2.EXE and ends. The helper leaves Altium libraries it doesn't know unchanged.
start_model_helper() {
    local mode="${AD26_PARALLEL_MODELS:-1}" loader="$WINE_BIN_DIR/ad26-models-loader.exe" library log
    export ALTIUM_PARALLEL_MODELS="$mode"
    [ "$mode" != 0 ] || return 0
    [ -f "$loader" ] && [ -f "$WINE_BIN_DIR/ad26-models.dll" ] || return 0
    log="$LOG_DIR/$TS-models.log"
    library="$(WINEDEBUG=-all "$WINE" winepath -w "$WINE_BIN_DIR/ad26-models.dll" 2>/dev/null)" &&
        ALTIUM_PARALLEL_MODELS_LOG="$(WINEDEBUG=-all "$WINE" winepath -w "$log" 2>/dev/null)" || return 0
    export ALTIUM_PARALLEL_MODELS_LOG
    WINEDEBUG=-all "$WINE" "$loader" "$library" </dev/null >> "$log" 2>&1 &
}

# Only this script may hold the run lock. Wine services, which can outlive Altium, must
# not inherit it, or Altium can't open again until they end. bash 3.2 gives background
# jobs a hidden copy of a descriptor that a redirection on a command closes, so a small
# helper holds the lock while this script lives, and the script closes its copy with exec.
hold_run_lock() {
    local owner=$$
    (
        exec </dev/null >/dev/null 2>&1
        while kill -0 "$owner" 2>/dev/null; do sleep 1; done
    ) &
    AD_RUN_LOCK_HELPER=$!
}

cmd_run() {
    local status=0 AD_RUN_LOCK_HELPER=""
    . "$KIT_DIR/tools/run-admission.sh"
    exec 9>>"$WORK_ROOT/.altium-run.lock" || die "Couldn't open the Altium run lock in $WORK_ROOT."
    /usr/bin/lockf -s -t 4 9 || status=$?
    if [ "$status" = 75 ] && ad_run_duplicate_start "$WORK_ROOT" "${ALTIUM_WINE_LAUNCHER-0}" "$#"; then
        exec 9>&-
        say "Altium Designer startup is already in progress; ignoring duplicate app launch."
        return 0
    fi
    if [ "$status" = 75 ] &&
       (exec 9>&-; offer_force_quit "Altium Designer is already running or still closing."); then
        status=0
        /usr/bin/lockf -s -t 15 9 || status=$?
    fi
    if [ "$status" = 0 ]; then
        # This newly acquired run owns the previous session's stop marker.
        # Clear it before setup/argv conversion, never after a new stop.
        rm -f "$WORK_ROOT/.altium-stopped"
        hold_run_lock
        ad_run_publish_admission "$WORK_ROOT" "$$" "$AD_RUN_LOCK_HELPER" || true
    fi
    exec 9>&-
    case "$status" in
        0) run_editor "$@" ;;
        75) say "Altium Designer is already running or closing in this installation." ;;
        *) die "Couldn't lock the Altium launch in $WORK_ROOT (exit $status)." ;;
    esac
}

ad26_native_open_clear() {
    unset WINE_MAC_FILE_DIALOG_HELPER WINE_MAC_FILE_DIALOG_INTERACTIVE \
        WINE_MAC_FILE_DIALOG_RELEASE_OPEN_EXACT WINE_MAC_FILE_DIALOG_RELEASE_PCB_ONLY \
        WINE_MAC_FILE_DIALOG_INTERACTIVE_SAVE WINE_MAC_FILE_DIALOG_INTERACTIVE_PCB_SAVE \
        WINE_MAC_FILE_DIALOG_SAVE WINE_MAC_FILE_DIALOG_LEGACY \
        WINE_MAC_FILE_DIALOG_REVIEW_LAZY_DESKTOP WINE_MAC_FILE_DIALOG_REVIEW_PCB_NEW_SAVE
}
ad26_native_open_configure() {
    ad26_native_open_clear
    [ "${AD26_NATIVE_OPEN-1}" = 1 ] || return 0
    case "${1##*/}" in X2.EXE|x2.exe) ;; *) return 0;; esac
    [ "$(uname -s)" = Darwin ] || return 0
    local major version helper="$KIT_DIR/modules/ad-native-picker" arch vendor arm translated editor_sha route model
    version="$(/usr/bin/sw_vers -productVersion)"; major="${version%%.*}"
    . "$KIT_DIR/tools/ad-native-picker/release-payload.sh"
    arch="$(uname -m)"
    vendor="$(/usr/sbin/sysctl -n machdep.cpu.vendor 2>/dev/null || true)"
    arm="$(/usr/sbin/sysctl -in hw.optional.arm64 2>/dev/null || true)"
    translated="$(/usr/sbin/sysctl -in sysctl.proc_translated 2>/dev/null || true)"
    # Retain exact Intel admission. ARM is a separate validated exact profile;
    # an explicit native Open opt-out still wins on every host.
    route=""
    if ad_native_open_lazy_admitted 1 "$arch" "$vendor" "$arm" "$translated"; then
        route=intel
    elif [ "${AD26_NATIVE_OPEN_ARM_REVIEW-1}" = 1 ] && [ "$arm" = 1 ]; then
        route=arm-review
    else
        return 0
    fi
    [ -f "$1" ] && [ ! -L "$1" ] || return 0
    editor_sha="$(shasum -a 256 < "$1" | cut -d ' ' -f 1)"
    if [ "$route" = intel ]; then
        ad_native_open_profile_admitted "${AD26_NATIVE_OPEN-1}" "$arch" "$vendor" "$arm" "$translated" "$major" "$editor_sha" || return 0
    else
        model="$(/usr/sbin/sysctl -n hw.model 2>/dev/null || true)"
        ad_native_open_arm_review_admitted "${AD26_NATIVE_OPEN-1}" "${AD26_NATIVE_OPEN_ARM_REVIEW-1}" \
            "$arch" "$arm" "$translated" "$model" "$version" "$editor_sha" || return 0
        ad_native_open_verify_arm_runtime "$EDITOR_LOADER" "$EDITOR_ARGV0" "$WINE_BIN_DIR" "$PREFIX" "$helper" || {
            warn "Exact ARM review Wine identity unavailable; keeping Windows dialog"
            return 0
        }
    fi
    if ! ad_native_open_verify_payload "${WINE_BIN_DIR%/bin}/lib/wine/x86_64-windows/comdlg32.dll" \
        "${WINE_BIN_DIR%/bin}/lib/wine/x86_64-windows/shell32.dll" "$helper"; then
        warn "Exact native Open payload unavailable or unverified; keeping Windows dialog"
        return 0
    fi
    export WINE_MAC_FILE_DIALOG_HELPER="$helper/ad-native-picker"
    export WINE_MAC_FILE_DIALOG_INTERACTIVE=1 WINE_MAC_FILE_DIALOG_RELEASE_OPEN_EXACT=1
    # Existing Intel admission remains unchanged. ARM qualification requires
    # a separate independently validated gate in addition to the exact native Open route.
    local save_route=0
    if [ "$route" = intel ] &&
       ad_native_pcb_save_admitted "${AD26_NATIVE_PCB_NEW_SAVE_REVIEW-1}" "$arch" "$vendor" "$arm" "$translated" \
           "$(/usr/sbin/sysctl -n hw.model 2>/dev/null || true)" "$version" "$editor_sha"; then
        save_route=1
    elif [ "$route" = arm-review ] &&
       ad_native_pcb_save_arm_admitted "${AD26_NATIVE_PCB_NEW_SAVE_REVIEW-1}" "${AD26_NATIVE_PCB_NEW_SAVE_ARM_REVIEW-1}" \
           "${AD26_NATIVE_OPEN-1}" "${AD26_NATIVE_OPEN_ARM_REVIEW-1}" "$arch" "$arm" "$translated" "$model" "$version" "$editor_sha"; then
        save_route=1
    fi
    if [ "$save_route" = 1 ] && \
       ad_native_open_verify_arm_runtime "$EDITOR_LOADER" "$EDITOR_ARGV0" "$WINE_BIN_DIR" "$PREFIX" "$helper" && \
       ad_native_open_hash_matches "${WINE_BIN_DIR%/bin}/lib/wine/x86_64-unix/winemac.so" 18ebd90568fea0b9eb135a7de41e8fac92497e801bc1530dd56d15c0ea4d4c8a; then
        export WINE_MAC_FILE_DIALOG_RELEASE_PCB_ONLY=1 WINE_MAC_FILE_DIALOG_INTERACTIVE_SAVE=1
        export WINE_MAC_FILE_DIALOG_INTERACTIVE_PCB_SAVE=1 WINE_MAC_FILE_DIALOG_SAVE=1
        export WINE_MAC_FILE_DIALOG_REVIEW_PCB_NEW_SAVE=1
    fi
    if [ "$route" = intel ] && ad_native_open_lazy_admitted "${AD26_NATIVE_OPEN_LAZY_DESKTOP-1}" "$arch" "$vendor" "$arm" "$translated"; then
        export WINE_MAC_FILE_DIALOG_REVIEW_LAZY_DESKTOP=1
    fi
}
# Exact guarded AD26 inactive-popup compatibility. Never admit inherited raw driver flags.
ad26_popup_review_clear() {
    unset WINE_MAC_AD26_POPUP_TRACE WINE_MAC_AD26_OWNER_POPUPS
}
ad26_popup_review_configure() {
    ad26_popup_review_clear
    local requested="${AD26_OWNER_POPUPS_REVIEW-1}"
    case "$requested" in auto|1) ;; *) [ "${AD26_POPUP_TRACE_REVIEW-0}" = 1 ] || return 0;; esac
    [ "$(uname -s)" = Darwin ] || return 0
    local exe="$1" arch arm translated vendor version major model editor_sha driver helper route fix=0
    case "${exe##*/}" in X2.EXE|x2.exe) ;; *) return 0;; esac
    [ -f "$exe" ] && [ ! -L "$exe" ] || return 0
    . "$KIT_DIR/tools/ad-native-picker/release-payload.sh"
    arch="$(uname -m)"
    arm="$(/usr/sbin/sysctl -in hw.optional.arm64 2>/dev/null || true)"
    translated="$(/usr/sbin/sysctl -in sysctl.proc_translated 2>/dev/null || true)"
    vendor="$(/usr/sbin/sysctl -n machdep.cpu.vendor 2>/dev/null || true)"
    version="$(/usr/bin/sw_vers -productVersion)"; major="${version%%.*}"
    editor_sha="$(sha256_of "$exe")" || return 0
    driver="${WINE_BIN_DIR%/bin}/lib/wine/x86_64-unix/winemac.so"
    ad_native_open_hash_matches "$driver" 18ebd90568fea0b9eb135a7de41e8fac92497e801bc1530dd56d15c0ea4d4c8a || return 0
    /usr/bin/codesign --verify --strict "$driver" 2>/dev/null || return 0
    if ad_native_open_profile_admitted 1 "$arch" "$vendor" "$arm" "$translated" "$major" "$editor_sha"; then
        route=intel
    else
        model="$(/usr/sbin/sysctl -n hw.model 2>/dev/null || true)"
        helper="$KIT_DIR/modules/ad-native-picker"
        ad_native_open_arm_review_admitted 1 1 "$arch" "$arm" "$translated" "$model" "$version" "$editor_sha" || return 0
        ad_native_open_verify_arm_runtime "$EDITOR_LOADER" "$EDITOR_ARGV0" "$WINE_BIN_DIR" "$PREFIX" "$helper" || return 0
        ad_native_open_verify_helper "$helper" || return 0
        route=air
    fi
    . "$KIT_DIR/tools/ad26-popup-review/policy.sh"
    ad26_popup_owner_requested "$requested" "$route" && fix=1
    [ "${AD26_POPUP_TRACE_REVIEW-0}" != 1 ] || export WINE_MAC_AD26_POPUP_TRACE=1
    [ "$fix" != 1 ] || export WINE_MAC_AD26_OWNER_POPUPS=1
    if [ "$fix" = 1 ] || [ "${AD26_POPUP_TRACE_REVIEW-0}" = 1 ]; then
        say "Using verified AD26 popup profile (trace=${AD26_POPUP_TRACE_REVIEW-0}, fix=$fix)"
    fi
    return 0
}
run_editor() {
    ad26_popup_review_clear
    ad26_native_open_clear
    ad26_schematic_profile_clear
    ad26_depth_transition_clear
    if altium_running; then
        if ! offer_force_quit "Altium Designer or its installer is already running."; then
            say "Altium Designer or its installer is already running in this prefix."
            return 0
        fi
        # Explicit Force Quit and Reopen starts a new session after cleanup.
        rm -f "$WORK_ROOT/.altium-stopped"
    fi
    document_argv_stopped && return 0
    ensure_setup
    document_argv_stopped && return 0
    local exe wine_exe metal_init="" relative_exe
    exe="$(find_altium_exe)"
    [ -n "$exe" ] || die "No Altium (X2.EXE or DXP.EXE) under C:\\Program Files yet. Install first."
    wine_exe="${exe##*/}"
    case "$wine_exe" in
        X2.EXE|x2.exe)
            # A previous interrupted pair update is unsafe for any AD26 renderer.
            if [ -e "$(dirname "$exe")/.altium-dxvk-pair-transaction" ] ||
               [ -L "$(dirname "$exe")/.altium-dxvk-pair-transaction" ]; then
                die "Interrupted DXVK pair update. Inspect the renderer transaction in the AD26 application directory before launching."
            fi
            case "${AD26_RENDERER:-dxvk}" in
                dxvk)
                    install_dxvk "$(dirname "$exe")"
                    if is_intel_mac; then
                        export DXVK_ALTIUM_SNORM_ROUND="${DXVK_ALTIUM_SNORM_ROUND:-1}"
                    fi
                    ;;
                dxmt)
                    select_ad26_dxmt
                    ;;
                *) die "Unknown AD26_RENDERER: $AD26_RENDERER" ;;
            esac
            # With the full path, webview2_watchdog finds the editor however Wine started it.
            relative_exe="${exe#"$PREFIX/drive_c/"}"
            wine_exe="C:\\${relative_exe//\//\\}"
            ;;
    esac
    case "$exe" in *DXP.EXE|*dxp.exe)
        grep -qw dotnet48 "$PREFIX/.altium-kit-deps" 2>/dev/null \
            || warn "Altium 17's .NET extensions need .NET 4.8: bash \"$KIT_DIR/altium-wine.sh\" deps dotnet48"
        if [ "${AD17_DXVK:-0}" = "1" ]; then
            [ -f "$(dirname "$exe")/d3d9.dll" ] || die "Install the optional AD17 d3d9.dll beside DXP.EXE first."
            EXTRA_DLLOVERRIDES="${EXTRA_DLLOVERRIDES:+$EXTRA_DLLOVERRIDES;}d3d9=n,b"
            if [ -n "${AD17_DXVK_ICD:-}" ]; then
                [ -f "$AD17_DXVK_ICD" ] || die "AD17_DXVK_ICD does not exist: $AD17_DXVK_ICD"
                export VK_DRIVER_FILES="$AD17_DXVK_ICD"
            fi
        fi ;;
    esac
    configure_ram_mappings
    export ALTIUM_CTRL_SHIFT_WHEEL="${AD_CTRL_SHIFT_WHEEL:-${ALTIUM_CTRL_SHIFT_WHEEL:-1}}"
    wine_env "$WINEDEBUG_RUN"
    stop_idle_editor_prefix
    prepare_editor_app "$exe"
    start_signed_wineserver
    apply_display_scale
    apply_wpf_rendering "$exe"
    # Match the sRGB GDI surfaces on both versions, including AD26's UI around its GPU canvas.
    case "$exe" in
        *X2.EXE|*x2.exe)
            configure_ad26_browser "$exe"
            export ALTIUM_MAC_SRGB="${AD26_SRGB_WINDOWS:-1}"
            # Skip .NET's profiling of code that is about to be recompiled; boards open faster.
            export DOTNET_TieredPGO="${DOTNET_TieredPGO:-0}"
            export ALTIUM_RESTORE_CLICKED_WINDOW_ORDER="${AD26_RESTORE_CLICKED_WINDOW_ORDER:-1}"
            export WINE_D2D_PRIMITIVE_CACHE="${AD26_D2D_PRIMITIVE_CACHE:-1}"
            export WINE_D2D_BATCH="${AD26_D2D_BATCH:-1}"
            # CefSharp's GPU process crashes under Wine. Running its software
            # compositor inside X2.EXE lets Wine display the embedded page.
            if [ "${AD26_CEF_SOFTWARE_RENDERING:-1}" = "1" ]; then
                set -- --disable-gpu --disable-gpu-compositing --in-process-gpu "$@"
            fi ;;
        *DXP.EXE|*dxp.exe) export ALTIUM_MAC_SRGB="${AD17_SRGB_WINDOWS:-1}" ;;
    esac
    # AD17's CefSharp GPU process spins under Wine. Software Chromium rendering
    # restores the Home page/reports without changing the PCB's Direct3D renderer.
    case "$exe" in *DXP.EXE|*dxp.exe)
        # Prefer the Rosetta JIT path measured with AD17 on Apple Silicon.
        # Keep an explicit setting available for comparison.
        if [ "${AD17_ROSETTA_JIT:-1}" = "1" ]; then
            export ROSETTA_DISABLE_AOT="${ROSETTA_DISABLE_AOT:-1}"
        fi
        export ALTIUM_D3D9_UPLOADS="${AD17_FAST_UPLOADS:-1}"
        export ALTIUM_D3D9_UPLOAD_HINTS="${AD17_FAST_UPLOAD_HINTS:-1}"
        export ALTIUM_D3D9_QUEUED_UP="${AD17_FAST_UP_DRAWS:-1}"
        export ALTIUM_PARALLEL_GDI="${AD17_PARALLEL_GDI:-1}"
        export ALTIUM_GDI_WORKERS="${AD17_GDI_WORKERS:-2}"
        export ALTIUM_NATIVE_GDI="${AD17_NATIVE_GDI:-1}"
        export ALTIUM_NATIVE_GDI_WORKERS="${AD17_NATIVE_GDI_WORKERS:-2}"
        export ALTIUM_SMOOTH_SCHEMATIC_PAN="${AD17_SMOOTH_SCHEMATIC_PAN:-1}"
        if [ "${AD17_CEF_SOFTWARE_RENDERING:-1}" = "1" ]; then
            set -- --disable-gpu --disable-gpu-compositing "$@"
        fi
        if [ "${AD17_GRID_CACHE:-0}" = "1" ]; then
            local grid_tools="${AD17_GRID_CACHE_DIR:-$WORK_ROOT/build/ad17-grid-cache}"
            if [ -f "$grid_tools/ad17-grid-cache-loader.exe" ] && [ -f "$grid_tools/ad17-grid-cache.dll" ]; then
                grid_tools="$(cd "$grid_tools" && pwd)"
                local grid_dll="Z:${grid_tools//\//\\}\\ad17-grid-cache.dll"
                "$WINE" "$grid_tools/ad17-grid-cache-loader.exe" --watch "$grid_dll" \
                    > "$LOG_DIR/$(date +%Y%m%d-%H%M%S)-grid-cache.log" 2>&1 &
            else
                warn "AD17 grid helper is missing; run tools/build-ad17-grid-cache.sh first."
            fi
        fi ;;
    esac
    # Altium interprets a Unix path as a new, empty document name. Translate
    # existing local files while retaining Windows paths and command switches.
    local arg convert_status windows_args=()
    for arg in "$@"; do
        convert_status=0
        document_argv_translate "$arg" || convert_status=$?
        if [ "$convert_status" = 125 ] || document_argv_stopped; then
            return 0
        fi
        if [ "$convert_status" = 124 ]; then
            die "Timed out translating document path: $arg"
        fi
        [ "$convert_status" = 0 ] || die "Couldn't translate document path: $arg"
        windows_args+=("$DOCUMENT_ARGV_RESULT")
    done
    document_argv_stopped && return 0
    case "$exe" in *X2.EXE|*x2.exe) start_model_helper ;; esac
    ad26_schematic_profile_configure "$exe"
    ad26_depth_transition_configure "$exe"
    ad26_native_open_configure "$exe"
    ad26_popup_review_configure "$exe"
    document_argv_stopped && return 0
    local started=$SECONDS rc=0
    if [ "${#windows_args[@]}" -eq 0 ]; then
        launch_logged altium "$(dirname "$exe")" "$wine_exe" || rc=$?
    else
        launch_logged altium "$(dirname "$exe")" "$wine_exe" "${windows_args[@]}" || rc=$?
    fi
    # The Altium app says "could not start" when this fails. A kill (Activity Monitor) or
    # a crash after Altium was up isn't a failed start, and its logs have the details.
    # Neither is `altium-wine.sh stop` or Force Quit and Reopen.
    if [ "$rc" -ge 128 ] || [ $((SECONDS - started)) -ge 60 ] || [ -e "$WORK_ROOT/.altium-stopped" ]; then
        return 0
    fi
    return "$rc"
}

cmd_hang_dump() {
    require_wine
    wine_env "-all"
    local out="$LOG_DIR/$TS-hangdump.txt"
    say "Collecting backtraces of all Wine processes (can take a minute)"
    {
        echo "# hang-dump $(date)"
        section "info process"
        "$WINE" winedbg --command "info process" 2>&1
        section "bt all"
        "$WINE" winedbg --command "bt all" 2>&1
    } > "$out"
    cp "$out" "$LOG_DIR/LATEST-hangdump.txt"
    say "Wrote logs/$(basename "$out")"
}

cmd_doctor() {
    local out="$LOG_DIR/$TS-doctor.txt"
    {
        section "system"
        sw_vers 2>&1; uname -a
        sysctl -n machdep.cpu.brand_string hw.memsize hw.optional.arm64 2>&1
        echo "rosetta: $(arch -x86_64 /usr/bin/true 2>/dev/null && echo yes || echo no)"
        df -h "$HOME" 2>&1
        echo "macports: $(command -v port || ls /opt/local/bin/port 2>/dev/null || echo none)"
        echo "cabextract: $(command -v cabextract || echo none)"
        section "kit"
        echo "KIT_DIR=$KIT_DIR"; echo "ALTIUM_DIR=$ALTIUM_DIR"; echo "WORK_ROOT=$WORK_ROOT"
        ls -la "$ALTIUM_DIR" 2>&1 | head -30
        section "config.sh"
        cat "$KIT_DIR/config.sh" 2>&1
        section "wine"
        if select_wine; then
            echo "app: $WINE_APP"; cat "$WINE_ROOT/VERSION" 2>/dev/null
            "$WINE" --version 2>&1
            ls "$WINE_APP/Contents/Resources/wine/lib/wine" 2>&1
        else
            echo "not installed"
        fi
        section "prefix"
        ls -la "$PREFIX" 2>&1
        cat "$PREFIX/.altium-kit-setup" "$PREFIX/.altium-kit-deps" 2>/dev/null
        grep -A3 -i '"ProductName"' "$PREFIX/system.reg" 2>/dev/null | head -8
        ls -la "$PREFIX/drive_c/Program Files/Altium" 2>&1
        section "patched builds"
        ls -la "$PATCHED_ROOT" 2>&1
        cat "$PATCHED_ROOT/PATCHES" 2>/dev/null
    } > "$out" 2>&1
    say "Wrote logs/$(basename "$out")"
}

cmd_wine() {
    require_wine
    wine_env "${WINEDEBUG_USER:-err+all}"
    [ $# -gt 0 ] || die "Usage: altium-wine.sh wine <program> [args]   e.g. wine winecfg"
    "$WINE" "$@"
}

cmd_stop() {
    if [ -z "$(prefix_pids)" ] && [ -z "$(run_lock_holders)" ]; then
        say "Altium Designer isn't running."
        return 0
    fi
    force_quit_altium
    if [ -n "$(prefix_pids)" ]; then
        die "Some Wine processes of this installation are still running."
    fi
    say "Altium Designer and its Wine processes are stopped."
}

cmd_reset() {
    case "$PREFIX" in "$WORK_ROOT/prefix"|"$WORK_ROOT/volume/prefix") ;; *) die "Refusing to delete unexpected path: $PREFIX" ;; esac
    [ -d "$PREFIX" ] || { say "No prefix at $PREFIX"; return 0; }
    if ask_yes "Delete the Wine prefix $PREFIX (Altium install inside it goes too)?"; then
        select_wine && WINEPREFIX="$PREFIX" "$WINESERVER" -k 2>/dev/null
        rm -rf "$PREFIX"
        say "Prefix deleted."
    fi
}

LAUNCHER_NAME="Altium Designer"

launcher_matches_root() {
    local script="$1/Contents/MacOS/altium-wine-launcher"
    if [ ! -L "$1" ] && [ -f "$1/Contents/Resources/altium-wine-signed" ]; then
        [ "$(/usr/bin/xattr -p local.altium-wine.root "$1" 2>/dev/null)" = "$WORK_ROOT" ]
        return
    fi
    [ ! -L "$1" ] && [ -f "$script" ] &&
        grep -qxF "export ALTIUM_WINE_ROOT=$(printf %q "$WORK_ROOT")" "$script"
}

altium_app_name() {  # altium_app_name EXE: the name macOS shows for this Altium
    case "$(basename "$1")" in
        # Altium 17 and older (DXP.EXE) keep their version in the name.
        DXP.EXE|dxp.exe) echo "$LAUNCHER_NAME $(basename "$(dirname "$1")" | sed 's/^AD//')" ;;
        *) echo "$LAUNCHER_NAME" ;;
    esac
}

launcher_kit() {  # the kit an app can run: macOS won't let one read these folders
    case "$KIT_DIR/" in
        "$HOME/Downloads/"*|"$HOME/Desktop/"*|"$HOME/Documents/"*) echo "$WORK_ROOT/kit" ;;
        *) echo "$KIT_DIR" ;;
    esac
}

altium_icns() {  # altium_icns EXE OUT: Altium's icon; fails without the Command Line Tools
    local tmp png status=1
    xcode-select -p >/dev/null 2>&1 || return 1
    tmp="$(mktemp -d)" || return 1
    if png="$(python3 "$KIT_DIR/tools/exe-icon.py" "$1" "$tmp/icon" 2>/dev/null)" &&
       sips -s format icns "$png" --out "$2" >/dev/null 2>&1; then
        status=0
    fi
    rm -rf "$tmp"
    return "$status"
}

launcher_script() {  # launcher_script KIT: the program that an Altium app runs when it's opened
    echo '#!/bin/bash'
    echo "# Generated by altium-wine.sh."
    printf 'export ALTIUM_WINE_ROOT=%q\n' "$WORK_ROOT"
    echo 'export ALTIUM_WINE_LAUNCHER=1'
    # The kit runs Altium as the app that was opened, so the Dock shows one icon.
    echo 'export ALTIUM_WINE_APP="$(cd "$(dirname "$0")/../.." && pwd -P)"'
    printf 'KIT=%q\n' "$1"
    sed -n '/^if \[ ! -f "\$KIT\/altium-wine.sh" \]/,$p' "$KIT_DIR/tools/app/altium-wine-launcher"
}

# The app that a running Altium belongs to. Wine on its own runs Altium from a bare "wine"
# program, which the Dock shows as another app, and Keep in Dock would save an icon that can't
# open Altium. Here the app's main program is the launcher, and Altium runs from the copy of
# Wine's loader next to it: macOS shows both as one app, and its Dock icon opens Altium
# whether or not it's running. The app is the one that was opened, or else the launcher in
# Applications, so there's a single icon.
EDITOR_LOADER=""   # the loader that starts Altium; empty: plain $WINE
EDITOR_ARGV0=""    # Wine's own loader, when EDITOR_LOADER is the one in the signed app
prepare_editor_app() {  # prepare_editor_app EXE
    EDITOR_LOADER="" EDITOR_ARGV0=""
    [ "${ALTIUM_WINE_DOCK_APP:-1}" = 1 ] || return 0
    local exe="$1" wine_dir unix_dir loader name candidate app="" id binary=wine managed="" managed_app=""
    wine_dir="$(dirname "$WINE_BIN_DIR")"
    unix_dir="$wine_dir/lib/wine/x86_64-unix"
    loader="$unix_dir/wine"
    name="$(altium_app_name "$exe")"
    if head -n 2 "$loader" 2>/dev/null | LC_ALL=C grep -aqF '# altium-wine app-control loader'; then
        # tools/app-control.py already gave this Wine an app.
        managed="$(sed -n "s/^ *exec '\(.*\.app\/Contents\/MacOS\/[^\/]*\)' \"\$@\"\$/\1/p" "$loader" | head -n 1)"
        loader="$unix_dir/wine.before-app-control"
        if [ -n "$managed" ] && [ -x "$managed" ]; then
            managed_app="$(cd "$(dirname "$managed")/../.." && pwd -P)"
            case "$managed_app" in "$(cd "$WORK_ROOT" && pwd -P)"/*.app) ;; *) managed_app="" ;; esac
        fi
    fi
    for candidate in "${ALTIUM_WINE_APP:-}" "$HOME/Applications/$name.app" "/Applications/$name.app"; do
        [ -n "$candidate" ] && launcher_matches_root "$candidate" && [ -w "$(dirname "$candidate")" ] || continue
        app="$(cd "$candidate" && pwd -P)" && break
    done
    if [ -n "$managed_app" ] && [ "$app" != "$managed_app" ]; then
        # A Dock icon may still point at it, so it has to open Altium too.
        id="$(app_bundle_id "$managed_app")" &&
            build_editor_app "$exe" "$managed_app" "$id" "$name" "$(basename "$managed")" "$loader" "$wine_dir"
    fi
    [ -n "$app" ] || app="${managed_app:-$WORK_ROOT/runtimes.noindex/$name.app}"
    [ "$app" != "$managed_app" ] || binary="$(basename "$managed")"
    id="$(app_bundle_id "$app")" || id="local.altium-wine.runtime.$(echo "$WORK_ROOT" | shasum | cut -c1-8)"
    if install_signed_app "$exe" "$app" "$name" "$binary" "$loader"; then
        # The signed app has no links to this Wine, so tell its loader and Vulkan where it is.
        EDITOR_ARGV0="$unix_dir/wine"
        mkdir -p "$WORK_ROOT/runtimes.noindex" &&
            printf '{"file_format_version": "1.0.0", "ICD": {"library_path": "%s", "api_version": "1.4.0", "is_portability_driver": true}}\n' \
                "$wine_dir/lib/libMoltenVK.dylib" > "$WORK_ROOT/runtimes.noindex/MoltenVK_icd.json"
    elif ! build_editor_app "$exe" "$app" "$id" "$name" "$binary" "$loader" "$wine_dir"; then
        warn "Couldn't prepare the app for Altium's Dock icon, so the Dock shows Altium as a separate Wine icon."
        return 0
    fi
    # macOS matches a running app by its real path, without symlinks.
    EDITOR_LOADER="$(cd "$app/Contents/MacOS" && pwd -P)/$binary"
}

app_bundle_id() {
    /usr/bin/plutil -extract CFBundleIdentifier raw -o - "$1/Contents/Info.plist" 2>/dev/null
}

# macOS ties file access to an app's signature. An ad hoc one changes with every build, so it asks
# again after each update. With this certificate in the keychain, the answer stays.
SIGNING_NAME="Altium and CircuitMaker on Wine (local)"
signing_identity() {  # the certificate's SHA-1, or - for ad hoc
    local id
    id="$(/usr/bin/security find-identity -p codesigning 2>/dev/null |
        awk -v n="\"$SIGNING_NAME\"" 'index($0, n) { print $2; exit }')"
    echo "${id:--}"
}
sign_app() {  # sign_app IDENTITY ARGS...; ad hoc if the certificate can't be used within 20 seconds
    local identity="$1"; shift
    if [ "$identity" != - ]; then
        /usr/bin/perl -e 'alarm 20; exec @ARGV' /usr/bin/codesign --force --timestamp=none --sign "$identity" "$@" 2>/dev/null && return 0
    fi
    /usr/bin/codesign --force --sign - "$@" 2>/dev/null
}

# A release contains the app already signed, so macOS keeps its answers (file access and so on)
# after updates, on every Mac. Nothing inside it may change: the folders are attributes, and
# Altium's icon, which can't be shipped, is set the way Finder does it.
install_signed_app() {  # install_signed_app EXE APP NAME BINARY LOADER; keeps a current one
    local exe="$1" app="$2" name="$3" binary="$4" loader="$5"
    local archive="$KIT_DIR/tools/app/signed-app.tar.gz" kit new="" ready stamp icon
    [ "${ALTIUM_WINE_SIGNED_APP:-1}" = 1 ] && [ "$name" = "$LAUNCHER_NAME" ] && [ "$binary" = wine ] &&
        [ -f "$archive" ] && [ -f "$archive.loader-sha256" ] || return 1
    # It was made from the loader of one Wine build.
    [ "$(shasum -a 256 < "$loader" | cut -d' ' -f1)" = "$(cat "$archive.loader-sha256")" ] || return 1
    kit="$(launcher_kit)"
    stamp="$(shasum -a 256 < "$archive" | cut -d' ' -f1)"
    if [ "$(/usr/bin/xattr -p local.altium-wine.stamp "$app" 2>/dev/null)" = "$stamp $kit" ] &&
       launcher_matches_root "$app" && /usr/bin/codesign --verify "$app" 2>/dev/null; then
        return 0
    fi
    mkdir -p "$(dirname "$app")" && new="$(mktemp -d "$(dirname "$app")/.altium-app.XXXXXXXX")" || return 1
    ready="$new/$name.app"; icon="$new/icon.icns"
    if tar -xzf "$archive" -C "$new" && /usr/bin/codesign --verify "$ready" 2>/dev/null; then
        cp "$app/Contents/Resources/AppIcon.icns" "$icon" 2>/dev/null || altium_icns "$exe" "$icon" || rm -f "$icon"
        [ ! -f "$icon" ] || /usr/bin/osascript -l JavaScript -e 'function run(a) {
            ObjC.import("AppKit"); const i = $.NSImage.alloc.initWithContentsOfFile(a[0]);
            return $.NSWorkspace.sharedWorkspace.setIconForFileOptions(i, a[1], 0); }' \
            "$icon" "$ready" >/dev/null 2>&1 || true
        if /usr/bin/xattr -w local.altium-wine.root "$WORK_ROOT" "$ready" &&
           /usr/bin/xattr -w local.altium-wine.kit "$kit" "$ready" &&
           /usr/bin/xattr -w local.altium-wine.stamp "$stamp $kit" "$ready" &&
           /usr/bin/codesign --verify "$ready" 2>/dev/null &&
           rm -rf "$app" && mv "$ready" "$app"; then
            rm -rf "$new"
            /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
                -f "$app" 2>/dev/null
            return 0
        fi
    fi
    rm -rf "$new"
    return 1
}

# wineserver opens Altium's files, and macOS asks and remembers for the bundle that it's in. Wine's own
# bundle is unsigned, so every update made macOS ask again, with all of Altium waiting for the answer.
# The signed app holds the same wineserver. A link in Wine's folder starts that one: it then finds
# Wine's files, and the clients that follow find it running.
start_signed_wineserver() {
    local signed link="$WINE_BIN_DIR/altium-wineserver"
    [ -n "$EDITOR_ARGV0" ] || return 0
    signed="$(dirname "$EDITOR_LOADER")/wineserver"
    # Another build of Wine must keep its own server.
    [ -x "$signed" ] && cmp -s "$signed" "$WINESERVER" || return 0
    ln -sfn "$signed" "$link" 2>/dev/null && "$link" </dev/null >/dev/null 2>&1 || true
}

build_editor_app() {  # build_editor_app EXE APP ID NAME BINARY LOADER WINE_DIR; keeps a current one
    local exe="$1" app="$2" id="$3" name="$4" binary="$5" loader="$6" wine_dir="$7"
    local launcher_icon="$app/Contents/Resources/AppIcon.icns"
    [ -f "$launcher_icon" ] || launcher_icon="$HOME/Applications/$name.app/Contents/Resources/AppIcon.icns"
    local kit stamp new contents icon_key="" identity
    [ -f "$loader" ] && [ -f "$wine_dir/lib/wine/x86_64-unix/ntdll.so" ] || return 1
    kit="$(launcher_kit)"
    identity="$(signing_identity)"
    stamp="$(
        {
            echo "2 $id $name $binary $wine_dir"
            [ "$identity" = - ] || echo "signed $identity"
            launcher_script "$kit"
            cat "$loader"
            cat "$launcher_icon" 2>/dev/null
        } | shasum -a 256 | cut -d' ' -f1
    )"
    if [ -x "$app/Contents/MacOS/$binary" ] &&
       [ "$(cat "$app/Contents/Resources/altium-wine-stamp" 2>/dev/null)" = "$stamp" ]; then
        return 0
    fi
    mkdir -p "$(dirname "$app")" && new="$(mktemp -d "$(dirname "$app")/.altium-app.XXXXXXXX")" || return 1
    contents="$new/Contents"
    if mkdir -p "$contents/MacOS" "$contents/Resources/vulkan/icd.d" &&
       cp "$loader" "$contents/MacOS/$binary" &&
       ln -s "$wine_dir/lib/wine/x86_64-unix/ntdll.so" "$contents/MacOS/ntdll.so" &&
       launcher_script "$kit" > "$contents/MacOS/altium-wine-launcher" &&
       chmod 755 "$new" "$contents/MacOS/$binary" "$contents/MacOS/altium-wine-launcher" &&
       echo "$stamp" > "$contents/Resources/altium-wine-stamp" &&
       # Vulkan looks for its driver inside the app. Keep Wine's MoltenVK working.
       printf '{"file_format_version": "1.0.0", "ICD": {"library_path": "%s", "api_version": "1.4.0", "is_portability_driver": true}}\n' \
           "$wine_dir/lib/libMoltenVK.dylib" > "$contents/Resources/vulkan/icd.d/MoltenVK_icd.json"
    then
        if cp "$launcher_icon" "$contents/Resources/AppIcon.icns" 2>/dev/null ||
           altium_icns "$exe" "$contents/Resources/AppIcon.icns"; then
            icon_key="<key>CFBundleIconFile</key><string>AppIcon</string>"
        fi
        cat > "$contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$name</string>
    <key>CFBundleDisplayName</key><string>$name</string>
    <key>CFBundleIdentifier</key><string>$id</string>
    <key>CFBundleExecutable</key><string>altium-wine-launcher</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>10.15</string>
    <key>NSPrincipalClass</key><string>WineApplication</string>
    $icon_key
</dict>
</plist>
EOF
        if name_editor_loader "$contents/MacOS/$binary" "$id" "$name" &&
           /usr/bin/plutil -lint "$contents/Info.plist" >/dev/null &&
           sign_app "$identity" --identifier "$id" "$contents/MacOS/$binary" &&
           sign_app "$identity" "$new" &&
           /usr/bin/codesign --verify "$new" 2>/dev/null &&
           rm -rf "$app" && mv "$new" "$app"; then
            /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
                -f "$app" 2>/dev/null
            return 0
        fi
    fi
    rm -rf "$new"
    return 1
}

# Wine's loader contains its own Info.plist, and macOS takes the running program's name and
# ID from there. Replace it with this app's, padded to the same length.
name_editor_loader() {  # name_editor_loader FILE ID NAME
    /usr/bin/perl -e '
        my ($file, $id, $name) = @ARGV;
        open(my $in, "<:raw", $file) or die;
        local $/;
        my $data = <$in>;
        close $in;
        my $plist = qq{<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>}
            . join("", map { "<key>$_->[0]</key><string>$_->[1]</string>" }
                ["CFBundleIdentifier", $id], ["CFBundleName", $name], ["CFBundleDisplayName", $name],
                ["CFBundlePackageType", "APPL"], ["CFBundleVersion", "1"],
                ["NSPrincipalClass", "WineApplication"]);
        my $end = "</dict></plist>\n";
        my $start = index($data, "<?xml");
        my $stop = index($data, "</plist>", $start);
        die if $start < 0 || $stop < 0 || index($data, "<?xml", $stop) >= 0;
        my $length = $stop + length("</plist>") - $start;
        die unless index(substr($data, $start, $length), "org.winehq.wine") >= 0;
        my $room = $length - length($plist) - length($end);
        die if $room < 0;
        substr($data, $start, $length) = $plist . (" " x $room) . $end;
        open(my $out, ">:raw", $file) or die;
        print $out $data or die;
        close $out or die;
    ' "$1" "$2" "$3" 2>/dev/null
}

cmd_launcher() {  # cmd_launcher [DIR]: a small .app that runs `altium-wine.sh run`, with Altium's icon
    local dir="${1:-$HOME/Applications}" app legacy exe name
    exe="$(find_altium_exe)"
    [ -n "$exe" ] || die "Altium isn't installed in $PREFIX yet; install it first."
    name="$(altium_app_name "$exe")"
    app="$dir/$name.app"
    legacy="$dir/$name (Wine).app"
    mkdir -p "$dir" || die "Can't create $dir"
    if [ -e "$app" ] || [ -L "$app" ]; then
        launcher_matches_root "$app" || die "Can't replace $app. It belongs to another application or installation."
    fi

    # macOS won't let an app read ~/Downloads, ~/Desktop or ~/Documents (it fails with
    # "Operation not permitted", without a prompt), so the launcher runs a copy of such a kit.
    local kit
    kit="$(launcher_kit)"
    if [ "$kit" != "$KIT_DIR" ]; then
        mkdir -p "$kit/logs"
        rsync -a --delete --exclude logs/ --exclude dist/ --exclude config.local.sh \
            --exclude .git/ --exclude .github/ --exclude __pycache__/ "$KIT_DIR/" "$kit/" \
            || die "Couldn't copy the kit to $kit"
        say "macOS blocks apps from reading $(dirname "$KIT_DIR"), so the launcher uses a copy of the kit:"
        say "  $kit  (run \"altium-wine.sh launcher\" again after changing the kit here)"
    fi
    rm -rf "$app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

    local icon_key=""
    # The icon is optional.
    if altium_icns "$exe" "$app/Contents/Resources/AppIcon.icns"; then
        icon_key="<key>CFBundleIconFile</key><string>AppIcon</string>"
    fi

    cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$name</string>
    <key>CFBundleIdentifier</key><string>local.altium-wine.launcher.$(echo "$WORK_ROOT" | shasum | cut -c1-8)</string>
    <key>CFBundleExecutable</key><string>altium-wine-launcher</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    $icon_key
</dict>
</plist>
EOF
    launcher_script "$kit" > "$app/Contents/MacOS/altium-wine-launcher"
    chmod +x "$app/Contents/MacOS/altium-wine-launcher" || die "Couldn't create the Altium launcher."
    /usr/bin/plutil -lint "$app/Contents/Info.plist" >/dev/null || die "The Altium launcher has an invalid Info.plist."
    local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    # Include backups that v1.5.17 already moved out of Applications.
    local backup_dir="$WORK_ROOT/backups/launchers.noindex" previous backup
    for previous in "$legacy" "$WORK_ROOT/backups"/launcher.????????/"$LAUNCHER_NAME"*' (Wine).app'; do
        launcher_matches_root "$previous" || continue
        mkdir -p "$backup_dir" && backup="$(mktemp -d "$backup_dir/launcher.XXXXXXXX")" \
            || die "Couldn't create a backup for $previous."
        "$lsregister" -u "$previous" 2>/dev/null || true
        mv "$previous" "$backup/" || die "Couldn't move $previous to $backup."
    done
    # Altium runs from this app, so add Wine's loader now instead of at the first start.
    if select_wine; then ALTIUM_WINE_APP="$app" prepare_editor_app "$exe"; fi
    touch "$app"
    "$lsregister" -f "$app" 2>/dev/null || true
    say "Created $app${icon_key:+ (with the Altium icon)}"
}

cmd_uninstall() {  # the kit's install.sh closes Altium and moves the installation to the Trash
    local args=(--uninstall --root "$WORK_ROOT")
    [ "${1:-}" = "--yes" ] && args+=(--yes)
    [ -f "$KIT_DIR/install.sh" ] || die "This kit has no install.sh; download the latest one and run: bash install.sh --uninstall"
    exec bash "$KIT_DIR/install.sh" "${args[@]}"
}

usage() { sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; }

main() {
    echo "# altium-wine.sh $*  ($(date); kit: $KIT_DIR)"
    local cmd="${1:-default}"
    [ $# -gt 0 ] && shift
    case "$cmd" in help|-h|--help|uninstall) ;; *) ensure_volume ;; esac
    case "$cmd" in
        default)
            ensure_setup
            cmd_deps
            cmd_install "$@"
            ;;
        setup)      cmd_setup "$@" ;;
        deps)       cmd_deps "$@" ;;
        install)    cmd_install "$@" ;;
        run)        cmd_run "$@" ;;
        stop)       cmd_stop ;;
        routing-guard)
            [ "$#" -eq 1 ] || die "Use routing-guard install or routing-guard restore."
            require_wine
            bash "$KIT_DIR/tools/ad26-routing/guard.sh" "$1" "$PREFIX" "$WINE"
            ;;
        hang-dump)  cmd_hang_dump ;;
        doctor)     cmd_doctor ;;
        wine)       cmd_wine "$@" ;;
        launcher)   cmd_launcher "$@" ;;
        reset)      cmd_reset ;;
        uninstall)  cmd_uninstall "$@" ;;
        help|-h|--help) usage ;;
        *) usage; die "Unknown command: $cmd" ;;
    esac
}

main "$@"
