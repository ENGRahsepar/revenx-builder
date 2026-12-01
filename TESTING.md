# Controlled RevenX device testing

## Current scope

The candidate is vanilla RevenX 6.12.119 with native xaga firmware, r54 UK 1.38, the guarded AFBC correction, the legacy Infinity X HWC adapter, and all six native camera sensors. It contains no root integration and no MGLRU. Local compilation and repacking do not prove device boot or hardware compatibility.

## Before flashing

- Flash only after explicit user confirmation. The builder and AK3 repositories never flash automatically.
- Keep the working Infinity X installation and a verified backup of its boot, vendor_boot, vendor_dlkm, and DTBO images, plus the existing working RevenX 6.12.38 candidate.
- Confirm the active slot and a reliable recovery/rollback path. Do not replace both slots with an unvalidated kernel.
- Keep Infinity's vendor, VCP/SSPM/GPUEB partition images, and restored camera userspace unchanged. Do not install KuruKurunel's customized vendor.
- Verify the ZIP integrity and compare `out/SHA256SUMS` with the actual package hash.
- Keep the device charged and do not interrupt image writes.

## Test sequence

1. Boot recovery first. Check kernel startup, UFS, first-stage mounts, RevenX logo, panel/backlight, touch, and `Unknown symbol`/duplicate-symbol errors.
2. Boot Android normally. Check normal init startup, `sys.boot_completed`, SurfaceFlinger, HWC, and PQ service registration. The legacy HWC diagnostic should appear when HWC uses the old layering ABI.
3. Verify `uname -a` reports 6.12.119-RevenX and every loaded module has matching 6.12.119-RevenX vermagic.
4. Check native GPUEB/VCP/SSPM probe and IPI errors, display frame takeover, brightness, refresh, screen off/on, and suspend/resume.
5. Check `/dev/mali0`, EGL, Vulkan 1.3, and actual 3D rendering. Preserve r54 UK 1.38; do not replace graphics userspace to mask a kernel failure.
6. Check RGB888/AFBC, video layers, screenshots, charging, USB, touch, camera preview/video, and every available sensor variant.
7. Check Wi-Fi, Bluetooth, modem/IMS, audio, and recovery reboot. Do not change unrelated vendor components during this first test.

## Evidence collection

If the device hangs before adbd starts, use the separate `BOOT_DEBUG=1 ./build.sh all` candidate after explicit confirmation. Its helper starts `/system/bin/sh` before SELinux loads, keeps that process alive for all captures, retries after 20, 40, and 60 seconds, and writes to `/metadata/revenx-debug`. It mounts `/metadata` read-write only when necessary for capture and opens every output file before SELinux loads, so delayed writes do not depend on later metadata permissions. It writes nowhere else. Return to recovery and mount `/metadata` read-only to retrieve the files. Do not use `/data` for these logs: it is encrypted and inaccessible in this failure state. The debug helper does not change props, SELinux policy, services, or boot configuration, and it is excluded from vanilla builds.

For live output with ADB available, the debug build disables legacy `g_serial` and exposes a ConfigFS `acm.gs0` console through the persistent `revenx-acm` link. Android retains control of FunctionFS ADB and UDC enumeration, and its `f1`-`f3`/`function*` reset operations do not remove the ACM link. The console uses `CON_ENABLED` without `CON_PRINTBUFFER`, so only new kernel messages are sent. After Android enumerates the composite, use `screen /dev/ttyACM0 115200` or `cat /dev/ttyACM0` on the build host; `adb` should remain available at the same time. VNL disables the console and does not create the composite function.

After Android starts, run this on the build host:

```bash
./scripts/collect-device-logs.sh
```

It writes read-only evidence to `out/device-logs/<timestamp>/` and does not change device props, services, SELinux, or partitions. Preserve recovery logs separately when Android ADB is unavailable.

Important evidence includes init failures, `Unknown symbol`, GPUEB/IPI errors, malformed HRT data, HWC/SurfaceFlinger crashes, PQ service availability, Mali release mismatches, camera errors, and IMS/modem failures.

## Rollback and next changes

If recovery or Android fails, return to the verified backup using the established recovery/fastboot path. Do not repeatedly flash experimental builds over the only working installation.

Analyze logs before changing anything else. Keep fixes narrow and reversible. PQ startup needs no adapter; unsupported rich PQ features must not receive fake success handlers. Keep any future BakaSU/SUSFS/LXC/NoMount work separate from this vanilla test. No OTA or validated release should be published from a successful build alone.

## Firmware-matched candidates

Build Aristotle candidates with `XAGA_VCP_FIRMWARE=aristotle` and a fresh `KERNEL_OUT`/`OUT_DIR`. Validation compares every packaged firmware image byte-for-byte with the selected profile. Installation writes `gpueb`, `sspm` and `vcp` on the active slot as well as the normal kernel images; confirm this before flashing. Keep the native images and a native-profile package for rollback before installing Aristotle firmware. Returning to 5.10 requires restoring native `gpueb`, `sspm` and `vcp`, not only the old kernel.

For the combined USB test, verify `adb devices` and `/dev/ttyACM0` at the same time. The ConfigFS link must remain `configs/b.1/revenx-acm` after Android USB resets, and `functions/ffs.adb` must appear through Android's normal `f1` link. Do not enable legacy `g_serial` in this candidate.
