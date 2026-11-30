#!/usr/bin/env bash
# Read-only RevenX device evidence collection. No device settings are changed.
set -Eeuo pipefail

WORKSPACE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../config.sh
source "$WORKSPACE/config.sh"
STAMP="$(date +%Y%m%d-%H%M%S)"
DEST="$OUT_DIR/device-logs/$STAMP"

command -v adb >/dev/null 2>&1 || {
    printf 'adb is required\n' >&2
    exit 1
}
adb get-state >/dev/null 2>&1 || {
    printf 'No authorized Android device is available\n' >&2
    exit 1
}
mkdir -p "$DEST"

capture() {
    local name="$1"
    shift
    printf '[RevenX logs] %s\n' "$name"
    if ! adb exec-out "$@" > "$DEST/$name.txt" 2> "$DEST/$name.err"; then
        printf 'capture failed: %s\n' "$*" >> "$DEST/$name.err"
    fi
}

capture metadata uname -a
capture properties getprop
capture modules cat /proc/modules
capture cmdline cat /proc/cmdline
capture cpu cat /proc/cpuinfo
capture memory cat /proc/meminfo
capture kernel-log dmesg
capture android-log logcat -d -b all
capture surfaceflinger dumpsys SurfaceFlinger
capture display dumpsys display
capture graphics dumpsys gfxinfo
capture camera dumpsys media.camera
capture battery dumpsys battery
capture radio dumpsys radio
capture sensors dumpsys sensorservice
capture selinux getenforce
capture device-nodes sh -c 'ls -la /dev/dri /dev/mali0 /dev/mi_display /dev/v4l 2>&1'
capture processes sh -c 'ps -A | grep -E "surfaceflinger|composer|pq@|vendor|camera|gpu"'

{
    printf 'Package: %s\n' "$PACKAGE_NAME"
    printf 'Kernel source: %s\n' "$KERNEL_SRC"
    printf 'Captured: %s\n' "$STAMP"
    printf 'Device fingerprint: '
    adb shell getprop ro.build.fingerprint | tr -d '\r'
    printf 'Kernel: '
    adb shell uname -a | tr -d '\r'
} > "$DEST/README.txt"

printf '[RevenX logs] Saved read-only evidence to %s\n' "$DEST"
