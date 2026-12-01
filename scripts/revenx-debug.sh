#!/system/bin/sh
# Debug-only Android userspace log bridge for the legacy ttyGS0 console.
# This does not change properties, services or gadget configuration.
echo "RevenX debug: userspace helper entered" > /dev/kmsg
cat /proc/cmdline > /dev/kmsg
cat /sys/fs/selinux/enforce > /dev/kmsg 2>&1

attempt=0
while [ "$attempt" -lt 180 ]; do
    if [ -x /system/bin/logcat ] && [ -S /dev/socket/logdw ]; then
        echo "RevenX debug: Android log bridge starting" > /dev/kmsg
        logcat -b all > /dev/kmsg 2>&1
        echo "RevenX debug: Android log bridge exited ($?)" > /dev/kmsg
    fi
    attempt=$((attempt + 1))
    sleep 1
done

echo "RevenX debug: Android log bridge unavailable" > /dev/kmsg
exit 1
