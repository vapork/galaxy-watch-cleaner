#!/usr/bin/env bash
# ==============================================================================
# Galaxy Watch Cleaner & Optimizer (macOS / Linux)
# Safe wireless ADB debloating, wakelock isolation, UI tuning & AOT compilation
# for Samsung Galaxy Watch 4 / 5 / 6 / 7 / Ultra (One UI Watch 5 - 8).
#
# Usage:
#   ./clean-galaxy-watch.sh [--target <WATCH_IP>:<PORT>] [--all | --safe | --optional | --watchfaces | --animations | --aot | --restore]
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CYAN='\033[0;36m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

header()  { echo -e "\n${CYAN}========================================================${NC}\n  $1\n${CYAN}========================================================${NC}"; }
success() { echo -e "  ${GREEN}[+]${NC} $1"; }
info()    { echo -e "  ${YELLOW}[*]${NC} $1"; }
fail()    { echo -e "  ${RED}[-]${NC} $1"; }

if ! command -v adb >/dev/null 2>&1; then
    fail "adb not found in PATH. Install Android SDK Platform Tools first."
    exit 1
fi

TARGET=""
DO_ALL=0
DO_SAFE=0
DO_OPTIONAL=0
DO_WATCHFACES=0
DO_ANIM=0
DO_AOT=0
DO_RESTORE=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --target)     TARGET="${2:-}"; shift 2 ;;
        --all)        DO_ALL=1; shift ;;
        --safe)       DO_SAFE=1; shift ;;
        --optional)   DO_OPTIONAL=1; shift ;;
        --watchfaces) DO_WATCHFACES=1; shift ;;
        --animations) DO_ANIM=1; shift ;;
        --aot)        DO_AOT=1; shift ;;
        --restore)    DO_RESTORE=1; shift ;;
        *)            fail "Unknown flag: $1"; exit 1 ;;
    esac
done

if [[ -n "$TARGET" ]]; then
    info "Connecting to $TARGET..."
    adb connect "$TARGET" >/dev/null || true
fi

if ! adb devices | grep -qE $'\tdevice$'; then
    while IFS= read -r line; do
        if [[ "$line" =~ _adb-tls-connect\._tcp[[:space:]]+([^[:space:]]+) ]]; then
            info "Discovered paired watch via mDNS at ${BASH_REMATCH[1]}. Connecting..."
            adb connect "${BASH_REMATCH[1]}" >/dev/null || true
        fi
    done < <(adb mdns services 2>/dev/null || true)
fi

WATCH_SERIAL=$(adb devices | awk '$2 == "device" {print $1; exit}')
if [[ -z "$WATCH_SERIAL" ]]; then
    fail "No active Wear OS device connected over ADB. Pass --target <WATCH_IP>:<PORT>."
    exit 1
fi

adb_sh() {
    adb -s "$WATCH_SERIAL" shell "$@" 2>&1 | tr -d '\r'
}

header "Galaxy Watch Cleaner - Target: $WATCH_SERIAL"
info "Model: $(adb_sh getprop ro.product.model) | Android: $(adb_sh getprop ro.build.version.release) | One UI: $(adb_sh getprop ro.build.version.oneui) | SoC: $(adb_sh getprop ro.hardware)"

if (( DO_ALL + DO_SAFE + DO_OPTIONAL + DO_WATCHFACES + DO_ANIM + DO_AOT + DO_RESTORE == 0 )); then
    echo -e "\n${YELLOW}Select an optimization option:${NC}"
    echo "  [1] Recommended Clean & Optimize (Safe Telemetry + Unused Watch Faces + 0.5x Animations + AOT Speed)"
    echo "  [2] Full Clean (Recommended + Optional Apps from packages/tier2-optional-apps.txt)"
    echo "  [3] Safe Telemetry, Bixby, Demo & AdServices Debloat Only"
    echo "  [4] Remove Unused Preloaded Watch Faces Only"
    echo "  [5] AOT Speed Compile Active Watch Apps + Watch Face"
    echo "  [6] Restore All Packages & Reset Animation Scales"
    echo "  [0] Exit"
    read -rp "Enter choice: " choice
    case "$choice" in
        1) DO_ALL=1 ;;
        2) DO_ALL=1; DO_OPTIONAL=1 ;;
        3) DO_SAFE=1 ;;
        4) DO_WATCHFACES=1 ;;
        5) DO_AOT=1 ;;
        6) DO_RESTORE=1 ;;
        *) exit 0 ;;
    esac
fi

read_pkg_list() {
    local file="$SCRIPT_DIR/$1"
    [[ -f "$file" ]] || return 0
    sed 's/#.*//' "$file" | awk 'NF {print $1}'
}

disable_pkg_safely() {
    local pkg="$1"
    adb_sh "pm list packages $pkg" | grep -qx "package:$pkg" || return 0
    local out
    out=$(adb_sh "pm disable-user --user 0 $pkg" || true)
    if echo "$out" | grep -qE "disabled-user|new state"; then
        success "Disabled: $pkg"
    else
        adb_sh "cmd appops set $pkg RUN_IN_BACKGROUND ignore" >/dev/null || true
        adb_sh "cmd appops set $pkg RUN_ANY_IN_BACKGROUND ignore" >/dev/null || true
        adb_sh "cmd appops set $pkg WAKE_LOCK ignore" >/dev/null || true
        info "$pkg protected — isolated via AppOps."
    fi
    adb_sh "am force-stop $pkg" >/dev/null || true
}

if (( DO_ALL || DO_SAFE )); then
    header "Removing Safe Telemetry, Unused Bixby & AdServices"
    while IFS= read -r pkg; do
        disable_pkg_safely "$pkg"
    done < <(read_pkg_list "packages/tier1-telemetry-bixby.txt")
    info "Restricting background alarms/wakelocks on GooglePartnerSetup..."
    adb_sh "cmd appops set com.google.android.partnersetup RUN_IN_BACKGROUND ignore" >/dev/null || true
    adb_sh "cmd appops set com.google.android.partnersetup WAKE_LOCK ignore" >/dev/null || true
    success "Tier 1 cleanup complete."
fi

if (( DO_OPTIONAL )); then
    header "Removing Optional / Redundant Watch Apps"
    THIRD_PARTY=$(adb_sh "pm list packages -3")
    while IFS= read -r pkg; do
        if echo "$THIRD_PARTY" | grep -qx "package:$pkg"; then
            if adb_sh "pm uninstall --user 0 $pkg" | grep -q "Success"; then
                success "Uninstalled (--user 0): $pkg"
            else
                disable_pkg_safely "$pkg"
            fi
        else
            disable_pkg_safely "$pkg"
        fi
    done < <(read_pkg_list "packages/tier2-optional-apps.txt")
    success "Tier 2 cleanup complete."
fi

if (( DO_ALL || DO_WATCHFACES )); then
    header "Disabling Unused Preloaded Watch Faces"
    WALL=$(adb_sh "dumpsys wallpaper | grep mWallpaperComponent=")
    while IFS= read -r pkg; do
        if echo "$WALL" | grep -q "$pkg"; then
            info "Skipping active watch face: $pkg"
            continue
        fi
        disable_pkg_safely "$pkg"
    done < <(read_pkg_list "packages/watchfaces-unused.txt")
    success "Unused watch face cleanup complete."
fi

if (( DO_ALL || DO_ANIM )); then
    header "Tuning UI Animation Scales (0.5x)"
    adb_sh "settings put global window_animation_scale 0.5" >/dev/null
    adb_sh "settings put global transition_animation_scale 0.5" >/dev/null
    adb_sh "settings put global animator_duration_scale 0.5" >/dev/null
    success "Animation scales set to 0.5x."
fi

if (( DO_ALL || DO_AOT )); then
    header "AOT Speed Compiling Active Watch Apps"
    TARGETS=(
        com.samsung.android.wear.shealth
        com.samsung.android.shealthmonitor
        com.google.android.wearable.healthservices
        com.google.android.wearable.assistant
        com.google.android.wearable.dwf.receiver
        com.google.android.apps.messaging
        com.google.android.apps.maps
        com.samsung.android.samsungpay.gear
        com.samsung.android.mediacontroller
        com.samsung.android.app.routines
    )
    ACTIVE_WF=$(adb_sh "dumpsys wallpaper | grep mWallpaperComponent=" | sed -n 's/.*ComponentInfo{\([^\/]*\)\/.*/\1/p' | head -n1 || true)
    if [[ -n "$ACTIVE_WF" && "$ACTIVE_WF" != "com.samsung.android.wearable.sysui" ]]; then
        TARGETS=("$ACTIVE_WF" "${TARGETS[@]}")
    fi
    while IFS= read -r pkg; do
        [[ -n "$pkg" ]] && TARGETS+=("$pkg")
    done < <(adb_sh "pm list packages -3 -e" | cut -d':' -f2)

    SEEN=" "
    for pkg in "${TARGETS[@]}"; do
        [[ "$SEEN" == *" $pkg "* ]] && continue
        SEEN="$SEEN$pkg "
        adb_sh "pm list packages -e $pkg" | grep -qx "package:$pkg" || continue
        info "Compiling $pkg to native ARM code (-m speed)..."
        if adb_sh "cmd package compile -m speed -f $pkg" | grep -q "Success"; then
            success "$pkg -> [status=speed]"
        fi
    done
    success "AOT compilation complete."
fi

if (( DO_RESTORE )); then
    header "Restoring Packages & Stock Animation Scales"
    for f in packages/tier1-telemetry-bixby.txt packages/tier2-optional-apps.txt packages/watchfaces-unused.txt; do
        while IFS= read -r pkg; do
            adb_sh "cmd package install-existing $pkg" >/dev/null || true
            adb_sh "pm enable $pkg" >/dev/null || true
            adb_sh "cmd appops set $pkg RUN_IN_BACKGROUND default" >/dev/null || true
            adb_sh "cmd appops set $pkg RUN_ANY_IN_BACKGROUND default" >/dev/null || true
            adb_sh "cmd appops set $pkg WAKE_LOCK default" >/dev/null || true
        done < <(read_pkg_list "$f")
    done
    adb_sh "cmd appops set com.google.android.partnersetup RUN_IN_BACKGROUND default" >/dev/null || true
    adb_sh "cmd appops set com.google.android.partnersetup WAKE_LOCK default" >/dev/null || true
    adb_sh "settings put global window_animation_scale 1.0" >/dev/null
    adb_sh "settings put global transition_animation_scale 1.0" >/dev/null
    adb_sh "settings put global animator_duration_scale 1.0" >/dev/null
    success "Stock state restored."
fi

header "System Health Summary"
adb_sh "head -n 6 /proc/meminfo"
adb_sh "df -h /data"
success "Done! Turn off Wireless debugging on your watch when finished to save battery."
