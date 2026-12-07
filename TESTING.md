# Controlled RevenX device testing

## Current scope

The development target is vanilla RevenX 7.3.0 with native xaga firmware, r54 UK 1.38, the guarded AFBC correction, the legacy Infinity X HWC adapter, and all six native camera sensors. It contains no root integration and no MGLRU. The 7.3 candidate is not yet device-validated; inherited 6.12 results do not count as 7.3 evidence. Local compilation and repacking do not prove device boot or hardware compatibility.

## Before flashing

- Flash only after explicit user confirmation. The builder and AK3 repositories never flash automatically.
- Require an unlocked/verification-relaxed device configuration. Strict locked/verified AVB boot is unsupported: the repacked boot/vendor_boot descriptors are not re-signed and vendor_dlkm has no signed hash-tree/FEC/footer. The supplied Infinity top-level boot digest already disagrees with the actual image, so `PATCH_VBMETA_FLAG` or `HASHTREE_DISABLED` alone cannot prove signed-boot compatibility. Do not install on a locked or verification-enforcing configuration.
- Keep the working Infinity X installation and a verified backup of its boot, vendor_boot, vendor_dlkm, and DTBO images, plus the existing working RevenX 6.12.38 candidate.
- Confirm the active slot and a reliable recovery/rollback path. Do not replace both slots with an unvalidated kernel.
- Keep Infinity's vendor, VCP/SSPM/GPUEB partition images, and restored camera userspace unchanged. Do not install KuruKurunel's customized vendor.
- Verify the ZIP integrity and compare `out/SHA256SUMS` with the actual package hash.
- Require `./build.sh validate` to finish with zero symbol/order errors and a stock-normal coverage pass. In `out/packaging`, inspect every `config/modules.normal-first-stage` entry for exactly one normal and recovery vendor_boot load, no `vendor_dlkm` file/load duplicate, and the required provider order: `zsmalloc` before `zram`, `reboot-mode` before `syscon-reboot-mode`, `spmi-mtk-pmif` before `spmi-mtk-mpu`, `xiaomi_touch` before `nvt36672c`, and the native SCPSYS/clock and EMI chains.
- Keep the device charged and do not interrupt image writes.

## Test sequence

1. Boot recovery first. Check kernel startup, UFS, first-stage mounts, RevenX logo, panel/backlight, touch, and `Unknown symbol`/duplicate-symbol errors.
2. Boot Android normally. Check normal init startup, `sys.boot_completed`, SurfaceFlinger, HWC, and PQ service registration. The legacy HWC diagnostic should appear when HWC uses the old layering ABI.
3. Verify `uname -a` reports 7.3.0-RevenX and every loaded module has matching 7.3.0-RevenX vermagic.
4. Check native GPUEB/VCP/SSPM probe and IPI errors, display frame takeover, brightness, refresh, screen off/on, and suspend/resume.
5. Check `/dev/mali0`, EGL, Vulkan 1.3, and actual 3D rendering. Preserve r54 UK 1.38; do not replace graphics userspace to mask a kernel failure.
6. Check RGB888/AFBC, video layers, screenshots, charging, USB, touch, camera preview/video, and every available sensor variant.
7. Check Wi-Fi, Bluetooth, modem/IMS, audio, and recovery reboot. Do not change unrelated vendor components during this first test.

## Evidence collection

If Android userspace fails before adbd is available, use the separate `BOOT_DEBUG=1` candidate after explicit confirmation. Its early helper waits for logd and bridges `logcat -b all` to `/dev/kmsg`, exposing the real AndroidRuntime/Zygote exception on the serial console. Debug packages set `enforcing=0` and `androidboot.selinux=permissive`; do not use this reduced-security mode for releases or daily use. Validation rejects either flag in VNL. The helper changes no properties, services or gadget configuration and does not mount or write `/data` or `/metadata`.

For live output before adbd starts, the debug build uses the proven `g_serial` CDC-ACM console with `CON_ENABLED` and without `CON_PRINTBUFFER`, so only new kernel messages are sent. After it enumerates, use `screen /dev/ttyACM0 115200` or `cat /dev/ttyACM0` on the build host. This is ACM-only and occupies the gadget, so ADB is unavailable in this debug variant; VNL disables it.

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

For the serial debug test, verify `/dev/ttyACM0` and capture output with `cat` or `screen`. Legacy `g_serial` intentionally prevents ADB from using the gadget; use the VNL/native rollback package when ADB is required.
