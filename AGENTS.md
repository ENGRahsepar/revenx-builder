# RevenX project instructions

- Use `JOBS=8` for kernel builds.
- Keep the vanilla `VNL` variant separate from future rooted RevenX variants.
- Do not reintroduce MGLRU.
- Preserve the guarded RGB888 AFBC correction; do not replace it with global mapper/format changes.
- Preserve r54 UK 1.38 and Vulkan 1.3 userspace compatibility.
- Use the existing xaga-6.12 AnyKernel3 layout; do not invent a new flashing format.
- Do not flash packages or publish releases without explicit user confirmation.
- Device evidence collection must remain read-only; do not change props, services, SELinux, or partitions during log capture.
- Keep `BOOT_DEBUG=1` separate from vanilla `VNL`. The optional helper starts `/system/bin/sh` before SELinux loads and keeps that process alive for all captures. It may mount `/metadata` read-write for capture and opens every output file before policy loads. It writes only to `/metadata/revenx-debug`, never `/data`, and must not alter boot configuration or device security settings. Debug builds must disable legacy `USB_G_SERIAL` and instead create a persistent ConfigFS `acm.gs0` console linked as `revenx-acm`, leaving Android's FunctionFS ADB functions and UDC under Android control. The console uses `CON_ENABLED` without `CON_PRINTBUFFER`; VNL must disable both `USB_G_SERIAL` and `U_SERIAL_CONSOLE` and must not include the USB composite setup.
- Run `./build.sh check` before builds and inspect package contents/module counts after packaging.
- Run `./build.sh validate` after packaging to verify both symbol suites, Infinity image sizes, kernel/DTB identity, first-stage module counts, and vendor_dlkm contents without flashing.
- Keep normal-boot and recovery load lists separate; derive both from the complete module dependency graph and include all required first-stage providers. Share vendor_boot providers required by vendor_dlkm across both modes.
- Validate both boot and recovery symbol order with combined in-tree and external-vendor `Module.symvers` data.
- Keep renamed module seeds in `config/module-aliases.txt` explicit and preserve the audited non-symbol probe dependencies in `config/module-dependencies.txt`; do not silently substitute similarly named drivers.
- When changing build behavior, update `README.md` and this file.
- Keep `native` and `aristotle` firmware profiles reproducible. `XAGA_VCP_FIRMWARE` must select the matching DTS, VCP modules and `gpueb.img`/`sspm.img`/`vcp.img` payload together; never mix profiles. Aristotle uses `xaga-aristotle.dts` without a fixed GPUEB memory reservation. Packages flash the included firmware only to the active slot when the user explicitly installs them. Preserve `firmware/xaga-native` for rollback.
