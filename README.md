# RevenX builder

RevenX is an independent xaga (MT6895) kernel build and AnyKernel3 packaging pipeline. It uses the KuruKurunel xaga base updated through Android 16/Linux 6.12.119 LTS and keeps the previous xaga update mechanics instead of creating a new flashing format.

## Current scope

- Build the kernel and all 316 modules with `JOBS=8`.
- Use AOSP Clang and isolated `kernel-build-tools` libelf headers/libraries.
- Build a complete depmod graph, then derive separate dependency-closed normal-boot and recovery vendor_boot manifests from the existing xaga seeds, sharing any providers required by vendor_dlkm across both modes.
- Place all remaining modules in vendor_dlkm and generate deterministic dependency-ordered `modules.load` files.
- Apply explicit xaga 5.10-to-6.12 filename aliases and audited non-symbol MediaTek probe dependencies from `config/`.
- Fail packaging on missing graph modules or dependency cycles; strip debug sections without removing `.symtab` or `__ksymtab`.
- Package `Image.zst`, `module.tar.xz`, `dt/dtb`, and `dt/dtbo.img` in the xaga-6.12 AnyKernel3 layout.
- Do not flash or publish artifacts automatically.

The stock DTBO from the current Infinity X build is reused. KuruKurunel's `xaga.dtb` supplies the 6.12 base. No MGLRU or root integration is included in the current VNL variant.

## Requirements

The current checkout expects these existing paths:

- Kernel source: `../revenx-6.12` (build artifacts are read from `../revenx-6.12/out`)
- AnyKernel3: `../revenx-anykernel3` (RevenX packages are written to `revenx-builder/out`)
- Clang: `~/esk_builder/clang`
- AOSP build tools: `~/infinity/prebuilts/kernel-build-tools/linux-x86`
- Module manifests: `~/esk_builder/modules/load`
- Stock DTBO: `~/infinity/out/target/product/xaga/dtbo.img`

Override paths and settings in the environment or `config.sh` as needed.

## Commands

```bash
./build.sh env       # show resolved settings
./build.sh check     # validate inputs without compiling
./build.sh kernel    # build kernel and in-tree modules
./build.sh modules   # build and stage vendor modules
./build.sh dtbs      # build xaga.dtb
./build.sh package   # package an existing build
./build.sh symbols   # check normal/recovery module symbols and load order
./build.sh rehearse  # repack and verify Infinity images locally, without flashing
./build.sh validate  # package, run both symbol checks, and rehearse locally
./build.sh all       # build and package everything
./build.sh clean     # remove only this builder's out/ directory
```

The complete build must run in this order: `kernel`, `modules`, `dtbs`, then `package`. Vendor modules require `out/kernel/Module.symvers` from the kernel build.

## Validation

See [TESTING.md](TESTING.md) for the controlled device-test sequence and rollback checklist.

`./build.sh package` verifies required inputs, splits actual module filenames, creates depmod metadata, writes a new AK3 zip, and records its SHA-256 in `out/SHA256SUMS`. Before any device test, inspect the zip and module counts. Flashing requires explicit user confirmation.

After an explicitly confirmed device test, collect read-only evidence with:

```bash
./scripts/collect-device-logs.sh
```

Logs are written to `out/device-logs/<timestamp>/`. The collector does not change device properties, services, SELinux state, or partitions. It captures kernel/Android logs, modules, device nodes, SurfaceFlinger, display, graphics, camera, battery, radio, and sensor state for compatibility triage.

For a boot hang before adbd starts, build a separate debug candidate with `BOOT_DEBUG=1 ./build.sh all`. After explicit user confirmation and flashing, its optional helper retries after 20, 40, and 60 seconds and writes diagnostics to `/metadata/revenx-debug` on the early-mounted, unencrypted metadata partition. The helper starts `/system/bin/sh` before SELinux loads and keeps that process alive for all captures, avoiding later `execute_no_trans` denials. It mounts `/metadata` read-write if needed and opens every output file before policy loads, so delayed captures do not depend on later metadata permissions. It writes nowhere else and never changes boot configuration or security settings. Recovery can mount `/metadata` read-only to retrieve the logs. Vanilla `VNL` builds do not include the helper.

For live kernel output with ADB available, `BOOT_DEBUG=1` disables legacy `g_serial` and creates a ConfigFS `acm.gs0` console linked as `revenx-acm`. Android's init and gadget HAL do not remove that link, so Android can add FunctionFS ADB normally and retain control of UDC enumeration. The console uses `CON_ENABLED` without `CON_PRINTBUFFER`, so only new messages are sent. After Android enumerates the composite gadget, use `screen /dev/ttyACM0 115200` (or `cat /dev/ttyACM0`) while `adb` remains available. This is debug-only; VNL disables `USB_G_SERIAL` and `U_SERIAL_CONSOLE` and does not create the ACM function.

## Firmware profiles

`XAGA_VCP_FIRMWARE=native` uses the native xaga DTS, VCP drivers and firmware in `../firmware/xaga-native`. `XAGA_VCP_FIRMWARE=aristotle` selects `xaga-aristotle.dts`, the modern VCP drivers and the developer-supplied Android 16 firmware in `../firmware/aristotle-os3.0.5`. Use fresh output directories when switching profiles.

Every package contains the matching `gpueb.img`, `sspm.img` and `vcp.img`. Installing the package writes those images to the active slot after the kernel images are prepared successfully. Do not install an Aristotle package without intending to replace these three firmware partitions. To restore native firmware, install a package built with `XAGA_VCP_FIRMWARE=native` before returning to the working 5.10 kernel. No package is installed automatically by the build or validation commands.
