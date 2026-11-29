# RevenX project instructions

- Use `JOBS=8` for kernel builds.
- Keep the vanilla `VNL` variant separate from future rooted RevenX variants.
- Do not reintroduce MGLRU.
- Preserve the guarded RGB888 AFBC correction; do not replace it with global mapper/format changes.
- Preserve r54 UK 1.38 and Vulkan 1.3 userspace compatibility.
- Use the existing xaga-6.12 AnyKernel3 layout; do not invent a new flashing format.
- Do not flash packages or publish releases without explicit user confirmation.
- Run `./build.sh check` before builds and inspect package contents/module counts after packaging.
- When changing build behavior, update `README.md` and this file.
