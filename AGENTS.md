# RevenX project instructions

- Use `JOBS=8` for kernel builds.
- For the Android 18 port, keep `KERNEL_VERSION=7.3.0` and the default source at `~/Documents/RevenX-android18-7.3`; the source/output path must not contain spaces because Linux 7.3 Kbuild rejects them. Treat the 316-module inventory and 6.12 aliases as historical until regenerated and audited from actual 7.3 outputs; never force packaging with missing modules.
- Keep the vanilla `VNL` variant separate from future rooted RevenX variants.
- Do not reintroduce MGLRU.
- Preserve the guarded RGB888 AFBC correction; do not replace it with global mapper/format changes.
- Preserve r54 UK 1.38 and Vulkan 1.3 userspace compatibility.
- Use the existing xaga-6.12 AnyKernel3 layout; do not invent a new flashing format.
- Do not flash packages or publish releases without explicit user confirmation.
- Device evidence collection must remain read-only; do not change props, services, SELinux, or partitions during log capture.
- Keep `BOOT_DEBUG=1` separate from vanilla `VNL`. Only debug packages may set `enforcing=0` and `androidboot.selinux=permissive` through AnyKernel, and validation must prove VNL has neither flag. The optional helper starts `/system/bin/sh` from a dedicated kernel thread after 20 seconds and bridges `logcat -b all` to `/dev/kmsg` for the serial console. Debug-only permissive flags and `printk.devkmsg=on` must be present in both the boot header and DTB. It must not mount or write `/data` or `/metadata`, change properties, services, gadget configuration, or device security settings beyond the explicitly requested debug-permissive mode. Debug builds use the proven legacy `g_serial` CDC-ACM console with `CON_ENABLED` and no `CON_PRINTBUFFER`. This is ACM-only and occupies the gadget, so ADB is unavailable in this variant; do not add the ConfigFS composite experiment back. VNL must disable `USB_G_SERIAL` and `U_SERIAL_CONSOLE`.
- Run `./build.sh check` before builds and inspect package contents/module counts after packaging.
- Run `./build.sh validate` after packaging to verify both symbol suites, Infinity image sizes, kernel/DTB identity, first-stage module counts, and vendor_dlkm contents without flashing.
- Keep normal-boot and recovery load lists separate; derive both from the complete module dependency graph and include all required first-stage providers. Share vendor_boot providers required by vendor_dlkm across both modes.
- Validate both boot and recovery symbol order with combined in-tree and external-vendor `Module.symvers` data.
- Keep renamed module seeds in `config/module-aliases.txt` explicit and preserve the audited non-symbol probe dependencies in `config/module-dependencies.txt`; do not silently substitute similarly named drivers.
- When changing build behavior, update `README.md` and this file.
- Keep `native` and `aristotle` firmware profiles reproducible. `XAGA_VCP_FIRMWARE` must select the matching DTS, VCP modules and `gpueb.img`/`sspm.img`/`vcp.img` payload together; never mix profiles. Aristotle uses `xaga-aristotle.dts` without a fixed GPUEB memory reservation. Packages flash the included firmware only to the active slot when the user explicitly installs them. Preserve `firmware/xaga-native` for rollback.
- Regenerate `out/kernel/.config` from `xaga_defconfig` before each source build target so defconfig corrections propagate to incremental builds. Run `modules_prepare` before external modules so `include/config/auto.conf` cannot retain superseded selections. Reapply the explicit VNL/debug overrides afterward; do not rely on `olddefconfig` to remove superseded built-in providers or restore `MALI_DEVFREQ`. Keep duplicate in-tree clock/pinctrl helpers disabled when their pinned external providers are packaged.
