#!/system/bin/sh
# Read-only RevenX diagnostics except for files in /metadata/revenx-debug.
OUT=/metadata/revenx-debug

# This process starts before Android loads SELinux policy. Prepare the mount
# and every output descriptor now; later captures must not depend on new
# metadata mount/open permissions after enforcement begins.
if ! grep -q ' /metadata ' /proc/mounts; then
    mkdir -p /metadata
    mount -t ext4 /dev/block/by-name/metadata /metadata || exit 1
fi
if grep -q ' /metadata [^ ]* [^ ]* ro' /proc/mounts; then
    mount -o remount,rw /metadata || exit 1
fi
mkdir -p "$OUT" || exit 1

exec 3>"$OUT/summary.txt"
exec 4>"$OUT/properties.txt"
exec 5>"$OUT/modules.txt"
exec 6>"$OUT/dmesg.txt"
exec 7>"$OUT/logcat.txt"
exec 8>"$OUT/surfaceflinger.txt"
exec 9>"$OUT/display.txt"
exec 10>"$OUT/battery.txt"

capture() {
    echo "== time ==" >&3
    date >&3
    cat /proc/uptime >&3
    echo "== kernel ==" >&3
    uname -a >&3
    cat /proc/cmdline >&3
    echo "== boot state ==" >&3
    getprop sys.boot_completed >&3
    getprop sys.boot_from_power_mode >&3
    getprop ro.bootmode >&3
    getprop init.svc.adbd >&3
    getprop init.svc.surfaceflinger >&3
    getprop init.svc.bootanim >&3
    getprop init.svc.pq-2-2 >&3
    getprop init.svc.vendor.pq-2-2 >&3
    echo "== processes ==" >&3
    ps -A >&3
    echo "== mounts ==" >&3
    cat /proc/mounts >&3
    echo "== display devices ==" >&3
    ls -la /dev/dri /dev/mali0 /dev/mi_display >&3 2>&1
    echo "== surfaceflinger ==" >&3
    pidof surfaceflinger >&3
    if pidof surfaceflinger >/dev/null 2>&1; then
        pid=$(pidof surfaceflinger)
        cat "/proc/$pid/status" >&3 2>&1
        cat "/proc/$pid/attr/current" >&3 2>&1
        grep -iE 'egl|mali|meow|drm' "/proc/$pid/maps" >&3 2>&1
    fi

    getprop >&4 2>&1
    cat /proc/modules >&5 2>&1
    dmesg >&6 2>&1 || return 1
    logcat -d -b all >&7 2>/dev/null || true
    dumpsys SurfaceFlinger >&8 2>/dev/null || true
    dumpsys display >&9 2>/dev/null || true
    dumpsys battery >&10 2>/dev/null || true
    sync
    echo "== done ==" >&3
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
