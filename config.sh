# shellcheck shell=bash
# shellcheck disable=SC2034

KERNEL_NAME="RevenX"
KERNEL_VERSION="7.3.0"
BOOT_DEBUG="${BOOT_DEBUG:-0}"
if [[ "$BOOT_DEBUG" == "1" ]]; then
    VARIANT="VNL-DEBUG"
elif [[ "$BOOT_DEBUG" == "0" ]]; then
    VARIANT="VNL"
else
    printf 'BOOT_DEBUG must be 0 or 1\n' >&2
    return 1
fi
LOCALVERSION="-RevenX"

KERNEL_SRC="${KERNEL_SRC:-$HOME/Documents/RevenX-android18-7.3}"
KERNEL_OUT="${KERNEL_OUT:-$KERNEL_SRC/out}"
AK3_DIR="${AK3_DIR:-$WORKSPACE/../revenx-anykernel3}"
OUT_DIR="${OUT_DIR:-$WORKSPACE/out}"
STOCK_DTBO="${STOCK_DTBO:-$HOME/infinity/out/target/product/xaga/dtbo.img}"
MODULE_MANIFEST_DIR="${MODULE_MANIFEST_DIR:-$HOME/esk_builder/modules/load}"

CLANG_BIN="${CLANG_BIN:-$HOME/esk_builder/clang/bin}"
LIBELF_ROOT="${LIBELF_ROOT:-$HOME/infinity/prebuilts/kernel-build-tools/linux-x86}"
JOBS="${JOBS:-8}"
XAGA_VCP_FIRMWARE="${XAGA_VCP_FIRMWARE:-native}"
FIRMWARE_ROOT="${FIRMWARE_ROOT:-$WORKSPACE/../firmware}"
case "$XAGA_VCP_FIRMWARE" in
    native)
        FIRMWARE_DIR="${FIRMWARE_DIR:-$FIRMWARE_ROOT/xaga-native}"
        ;;
    aristotle)
        FIRMWARE_DIR="${FIRMWARE_DIR:-$FIRMWARE_ROOT/aristotle-os3.0.5}"
        ;;
    *)
        printf 'XAGA_VCP_FIRMWARE must be native or aristotle\n' >&2
        return 1
        ;;
esac

KBUILD_BUILD_USER="A.Rahsepar"
KBUILD_BUILD_HOST="ENGRahseparsHOST"
KBUILD_BUILD_VERSION="1"

PACKAGE_NAME="$KERNEL_NAME-$KERNEL_VERSION-$VARIANT-AnyKernel3.zip"
