#!/usr/bin/env bash
# RevenX build entry point for xaga (MT6895).

set -Eeuo pipefail

WORKSPACE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=config.sh
source "$WORKSPACE/config.sh"
# shellcheck source=scripts/package.sh
source "$WORKSPACE/scripts/package.sh"

log() {
    printf '[RevenX] %s\n' "$*"
}

die() {
    printf '[RevenX] ERROR: %s\n' "$*" >&2
    exit 1
}

usage() {
    cat <<'EOF'
Usage: ./build.sh [env|check|config|prepare|kernel|modules|dtbs|package|symbols|rehearse|validate|all|clean]

  env       Print resolved build settings.
  check     Validate sources, tools, manifests and stock DTBO without compiling.
  config    Refresh the kernel configuration.
  prepare   Run olddefconfig and modules_prepare.
  kernel    Build Image.gz and in-tree modules.
  modules   Build and stage vendor modules.
  dtbs      Build xaga.dtb.
  package   Build the RevenX AnyKernel3 zip from existing artifacts.
  symbols   Check normal and recovery module symbols and load order.
  rehearse  Repack and verify Infinity images locally without flashing.
  validate  Run package, symbols and rehearsal validation.
  all       Run check, kernel, modules, dtbs and package.
  clean     Remove only this builder's out/ directory.
EOF
}

check_inputs() {
    local command_name
    local firmware
    local profile
    local expected
    local actual

    [[ -x "$KERNEL_SRC/build.sh" ]] || die "Missing kernel build script: $KERNEL_SRC/build.sh"
    [[ -f "$KERNEL_SRC/modules.xaga" ]] || die "Missing module manifest: $KERNEL_SRC/modules.xaga"
    [[ -x "$AK3_DIR/tools/ak3-core.sh" ]] || die "Missing AnyKernel3 core: $AK3_DIR/tools/ak3-core.sh"
    [[ -f "$STOCK_DTBO" ]] || die "Missing stock DTBO: $STOCK_DTBO"
    [[ -f "$LIBELF_ROOT/include/libelf.h" ]] || die "Missing libelf headers: $LIBELF_ROOT/include"
    [[ -f "$LIBELF_ROOT/include/dwarf.h" ]] || die "Missing elfutils headers: $LIBELF_ROOT/include"
    [[ -x "$CLANG_BIN/clang" ]] || die "Missing clang: $CLANG_BIN/clang"
    [[ -x "$CLANG_BIN/llvm-strip" ]] || die "Missing llvm-strip: $CLANG_BIN/llvm-strip"
    [[ -f "$MODULE_MANIFEST_DIR/modules.load" ]] || die "Missing stock normal manifest"
    [[ -f "$MODULE_MANIFEST_DIR/modules.load.vendor_boot" ]] || die "Missing vendor_boot manifest"
    [[ -f "$MODULE_MANIFEST_DIR/modules.load.recovery" ]] || die "Missing recovery manifest"
    [[ -f "$WORKSPACE/scripts/module_graph.py" ]] || die "Missing module graph helper"
    [[ -f "$WORKSPACE/scripts/check_syms.py" ]] || die "Missing symbol checker"
    [[ -f "$WORKSPACE/scripts/check_stock_coverage.py" ]] || die "Missing stock coverage checker"
    [[ -f "$WORKSPACE/scripts/validate_symbols.sh" ]] || die "Missing symbol validation driver"
    if [[ "$BOOT_DEBUG" == "1" && ! -f "$WORKSPACE/scripts/revenx-debug.sh" ]]; then
        die "Missing early-boot debug script"
    fi
    [[ -f "$WORKSPACE/config/module-aliases.txt" ]] || die "Missing module aliases"
    [[ -f "$WORKSPACE/config/module-dependencies.txt" ]] || die "Missing extra module dependencies"
    [[ -f "$WORKSPACE/config/modules.deferred" ]] || die "Missing deferred module inventory"
    [[ -f "$WORKSPACE/config/modules.normal-first-stage" ]] || die "Missing normal first-stage supplement"
    [[ -f "$WORKSPACE/config/modules.recovery-second-overlap" ]] || die "Missing recovery/second-stage overlap inventory"
    [[ -f "$WORKSPACE/config/modules.stock-omissions" ]] || die "Missing stock omission dispositions"
    [[ -f "$WORKSPACE/config/firmware-hashes.txt" ]] || die "Missing firmware hash manifest"
    for firmware in gpueb sspm vcp; do
        [[ -s "$FIRMWARE_DIR/$firmware.img" ]] || \
            die "Missing $XAGA_VCP_FIRMWARE firmware: $FIRMWARE_DIR/$firmware.img"
    done
    while read -r profile firmware expected; do
        [[ -z "$profile" || "${profile:0:1}" == "#" || "$profile" != "$XAGA_VCP_FIRMWARE" ]] && continue
        actual="$(sha256sum "$FIRMWARE_DIR/$firmware")"
        actual="${actual%% *}"
        [[ "$actual" == "$expected" ]] || \
            die "Firmware hash mismatch: $XAGA_VCP_FIRMWARE/$firmware.img"
    done < "$WORKSPACE/config/firmware-hashes.txt"

    for command_name in make python3 depmod zstd zip xz tar sha256sum; do
        command -v "$command_name" >/dev/null || die "Missing host command: $command_name"
    done
}

print_env() {
    cat <<EOF
KERNEL_NAME=$KERNEL_NAME
KERNEL_VERSION=$KERNEL_VERSION
VARIANT=$VARIANT
KERNEL_SRC=$KERNEL_SRC
KERNEL_OUT=$KERNEL_OUT
AK3_DIR=$AK3_DIR
OUT_DIR=$OUT_DIR
STOCK_DTBO=$STOCK_DTBO
MODULE_MANIFEST_DIR=$MODULE_MANIFEST_DIR
CLANG_BIN=$CLANG_BIN
LIBELF_ROOT=$LIBELF_ROOT
JOBS=$JOBS
XAGA_VCP_FIRMWARE=$XAGA_VCP_FIRMWARE
FIRMWARE_DIR=$FIRMWARE_DIR
BOOT_DEBUG=$BOOT_DEBUG
PACKAGE_NAME=$PACKAGE_NAME
EOF
}

run_kernel_target() {
    local target="$1"

    log "Running $target with JOBS=$JOBS"
    (
        cd "$KERNEL_SRC"
        export PATH="$CLANG_BIN:$PATH"
        export HOSTCFLAGS="-I$LIBELF_ROOT/include"
        export HOSTLDFLAGS="-L$LIBELF_ROOT/lib64 -Wl,-rpath,$LIBELF_ROOT/lib64"
        export JOBS XAGA_VCP_FIRMWARE LOCALVERSION BOOT_DEBUG
        export KBUILD_BUILD_USER KBUILD_BUILD_HOST KBUILD_BUILD_VERSION
        export OUT_DIR="$KERNEL_OUT"
        ./build.sh config
        if [[ "$BOOT_DEBUG" == "1" ]]; then
            export KCFLAGS="-DREVENX_BOOT_DEBUG"
            ./scripts/config --file "$KERNEL_OUT/kernel/.config" -d STATIC_USERMODEHELPER
            ./scripts/config --file "$KERNEL_OUT/kernel/.config" -e USB_G_SERIAL -e U_SERIAL_CONSOLE
        else
            unset KCFLAGS
            ./scripts/config --file "$KERNEL_OUT/kernel/.config" -e STATIC_USERMODEHELPER
            ./scripts/config --file "$KERNEL_OUT/kernel/.config" -d USB_G_SERIAL -d U_SERIAL_CONSOLE
        fi
        ./build.sh "$target"
    )
}

main() {
    local target="${1:-all}"

    case "$target" in
        env)
            print_env
            ;;
        check)
            check_inputs
            log "Source, toolchain, manifests and stock DTBO are present"
            ;;
        config|prepare|kernel|modules|dtbs)
            check_inputs
            run_kernel_target "$target"
            ;;
        package)
            check_inputs
            package_revenx
            ;;
        symbols)
            check_inputs
            "$WORKSPACE/scripts/validate_symbols.sh"
            ;;
        rehearse)
            check_inputs
            "$WORKSPACE/scripts/rehearse_aosp.sh"
            ;;
        validate)
            check_inputs
            package_revenx
            "$WORKSPACE/scripts/validate_symbols.sh"
            "$WORKSPACE/scripts/rehearse_aosp.sh"
            ;;
        all)
            check_inputs
            run_kernel_target kernel
            run_kernel_target modules
            run_kernel_target dtbs
            package_revenx
            ;;
        clean)
            [[ -n "$OUT_DIR" && "$OUT_DIR" == "$WORKSPACE/out" ]] || die "Refusing to clean $OUT_DIR"
            rm -rf "$OUT_DIR"
            log "Removed $OUT_DIR"
            ;;
        -h|--help|help)
            usage
            ;;
        *)
            usage >&2
            die "Unknown target: $target"
            ;;
    esac
}

main "$@"
