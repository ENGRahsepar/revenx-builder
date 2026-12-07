# RevenX builder

RevenX is an independent xaga (MT6895) kernel build and AnyKernel3 packaging pipeline. This checkout targets the `revenx-android18-7.3` development branch and Android 18/Linux 7.3.0 while keeping the previous xaga update mechanics instead of creating a new flashing format. The 7.3 source and build remain unvalidated until the checks in this document complete successfully.

## Current scope

- Build the kernel and all source-selected modules with `JOBS=8`; the 316-module count is historical 6.12 evidence until the 7.3 inventory is generated.
- Use AOSP Clang and isolated `kernel-build-tools` libelf headers/libraries.
- Build a complete depmod graph, then derive separate dependency-closed normal-boot and recovery vendor_boot manifests from the existing xaga seeds, sharing any providers required by vendor_dlkm across both modes.
- Keep the audited stock-normal entries in `config/modules.normal-first-stage` loaded when recovery-first placement would otherwise remove them from the shared vendor_dlkm payload; do not promote the entire stock generic load list.
- Place all remaining modules in vendor_dlkm and generate deterministic dependency-ordered `modules.load` files.
- Apply the explicit audited xaga filename aliases and non-symbol MediaTek probe dependencies from `config/`; revalidate aliases against actual 7.3 module filenames instead of silently substituting drivers.
- Fail packaging on missing graph modules or dependency cycles; strip debug sections without removing `.symtab` or `__ksymtab`.
- Package `Image.zst`, `module.tar.xz`, `dt/dtb`, and `dt/dtbo.img` in the xaga-6.12 AnyKernel3 layout.
- Do not flash or publish artifacts automatically.

The stock DTBO from the current Infinity X build is reused. The RevenX `xaga.dtb` supplies the 7.3 base after it builds successfully. No MGLRU or root integration is included in the current VNL variant.

## Requirements

The current checkout expects these existing paths:

- Kernel source: `~/Documents/RevenX-android18-7.3` (build artifacts are read from `~/Documents/RevenX-android18-7.3/out`). The path must not contain spaces; Linux 7.3 Kbuild rejects them.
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
./build.sh config    # regenerate .config from xaga_defconfig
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

`./build.sh validate` also runs `scripts/check_stock_coverage.py`: every stock-normal module included in the package must either appear in the generated normal load list or remain available for deferred loading from `vendor_dlkm`. This prevents recovery-first union staging from silently removing a normal-boot provider while the symbol suites still pass. Any stock name absent from every payload must have an explicit built-in, replacement, alternate-hardware, or test-only disposition in `config/modules.stock-omissions`; unknown omissions and stale records for restored modules both fail validation.

Current 7.3 local evidence is `validate-013.log`: 377 staged modules, zero errors in the 368-module normal and 362-module recovery symbol suites, 174 stock entries passing coverage with 25 documented omissions, 215 vendor_boot and 164 vendor_dlkm files, and a successful no-flash Infinity rehearsal. It includes the NORMAL direct-coupled camera restoration, focused 32x8 AFBC support, field-wise legacy MML/CHIST translation, USB-net/DVFSRC/kshrink providers, and a single stock ISP70 DPE owner. The earlier `out-clean-validate010` run independently reproduced the build/package gates from fresh output directories before these final corrections. Final `validate-013` ZIP SHA-256 is `90a3c16444c12e1559d7a9581a26731311c718cd520a9f255222fcca5ef85f0e`. Power cleanup is split by boot mode: recovery uses vendor_boot, normal mode uses vendor_dlkm, and both lists finish with clock cleanup before PM cleanup; only these two files are intentionally duplicated. MML context acquisition failures return `-ENODEV`, AFBC is excluded from secure-GEM handling, and the backlight trigger uses the non-sleeping API. The separate `BOOT_DEBUG=1` USB-serial package also passes rehearsal (SHA-256 `ddf4c29701bfac7982dfd5209a366846a84d4e476046cde0562d4d93fcc073ac`). These results are not a device boot or HAL compatibility claim.

After an explicitly confirmed device test, collect read-only evidence with:

```bash
./scripts/collect-device-logs.sh
```

Logs are written to `out/device-logs/<timestamp>/`. The collector does not change device properties, services, SELinux state, or partitions. It captures kernel/Android logs, modules, device nodes, SurfaceFlinger, display, graphics, camera, battery, radio, and sensor state for compatibility triage.

For Android userspace failures before adbd is available, `BOOT_DEBUG=1` starts an early helper that waits for logd and bridges `logcat -b all` to `/dev/kmsg`. The real AndroidRuntime/Zygote exception then appears on the serial console. Debug packages also set `enforcing=0` and `androidboot.selinux=permissive` through AnyKernel; this deliberately reduces security and is debug-only. The helper changes no properties, services or gadget configuration and does not mount or write `/data` or `/metadata`. Vanilla `VNL` remains enforcing and excludes the helper.

For live kernel output before adbd starts, `BOOT_DEBUG=1` enables the proven `g_serial` CDC-ACM console with `CON_ENABLED` and without `CON_PRINTBUFFER`, so only new messages are sent and the ring is not replayed. After the gadget enumerates on the host, use `screen /dev/ttyACM0 115200` (or `cat /dev/ttyACM0`). This is ACM-only and occupies the USB gadget, so ADB is unavailable in this debug variant; VNL disables `USB_G_SERIAL` and `U_SERIAL_CONSOLE`.

## Firmware profiles

`XAGA_VCP_FIRMWARE=native` uses the native xaga DTS, VCP drivers and firmware in `../firmware/xaga-native`. `XAGA_VCP_FIRMWARE=aristotle` selects `xaga-aristotle.dts`, the modern VCP drivers and the developer-supplied Android 16 firmware in `../firmware/aristotle-os3.0.5`. Use fresh output directories when switching profiles.

Every package contains the matching `gpueb.img`, `sspm.img` and `vcp.img`. Installing the package writes those images to the active slot after the kernel images are prepared successfully. Do not install an Aristotle package without intending to replace these three firmware partitions. To restore native firmware, install a package built with `XAGA_VCP_FIRMWARE=native` before returning to the working 5.10 kernel. No package is installed automatically by the build or validation commands.
