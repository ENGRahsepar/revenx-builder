#!/system/bin/sh
# Read-only RevenX diagnostics except for files in /metadata/revenx-debug.
OUT=/metadata/revenx-debug

capture() {
    if ! grep -q ' /metadata ' /proc/mounts; then
        mkdir -p /metadata
        mount -t ext4 /dev/block/by-name/metadata /metadata || return 1
    fi
    if grep -q ' /metadata [^ ]* [^ ]* ro' /proc/mounts; then
        mount -o remount,rw /metadata || return 1
    fi
    mkdir -p "$OUT" || return 1
    exec > "$OUT/summary.txt" 2>&1

    echo "== time =="
    date
    cat /proc/uptime
    echo "== kernel =="
    uname -a
    cat /proc/cmdline
    echo "== boot state =="
    getprop sys.boot_completed
    getprop sys.boot_from_power_mode
    getprop ro.bootmode
    getprop init.svc.adbd
    getprop init.svc.surfaceflinger
    getprop init.svc.bootanim
    getprop init.svc.pq-2-2
    getprop init.svc.vendor.pq-2-2
    echo "== processes =="
    ps -A
    echo "== mounts =="
    cat /proc/mounts
    echo "== display devices =="
    ls -la /dev/dri /dev/mali0 /dev/mi_display 2>&1
    echo "== surfaceflinger =="
    pidof surfaceflinger
    if pidof surfaceflinger >/dev/null 2>&1; then
        pid=$(pidof surfaceflinger)
        cat "/proc/$pid/status" 2>&1
        cat "/proc/$pid/attr/current" 2>&1
        grep -iE 'egl|mali|meow|drm' "/proc/$pid/maps" 2>&1
    fi

    getprop > "$OUT/properties.txt" 2>&1
    cat /proc/modules > "$OUT/modules.txt" 2>&1
    dmesg > "$OUT/dmesg.txt" 2>&1
    logcat -d -b all > "$OUT/logcat.txt" 2>/dev/null || true
    dumpsys SurfaceFlinger > "$OUT/surfaceflinger.txt" 2>/dev/null || true
    dumpsys display > "$OUT/display.txt" 2>/dev/null || true
    dumpsys battery > "$OUT/battery.txt" 2>/dev/null || true
    sync
    echo "== done =="
}

for delay in 20 20 20; do
    sleep "$delay"
    echo "RevenX debug capture start" > /dev/kmsg
    if capture; then
        echo "RevenX debug capture completed" > /dev/kmsg
        exit 0
    fi
done

echo "RevenX debug capture failed" > /dev/kmsg
exit 1
