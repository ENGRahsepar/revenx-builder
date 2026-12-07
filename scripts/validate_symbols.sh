#!/usr/bin/env bash
# Validate normal and recovery module symbols/order for the current package.
set -Eeuo pipefail

WORKSPACE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../config.sh
source "$WORKSPACE/config.sh"
P="$OUT_DIR/packaging"
S="$OUT_DIR/symbol-check"
[[ -x "$CLANG_BIN/llvm-nm" ]] || {
    printf 'Missing llvm-nm: %s\n' "$CLANG_BIN/llvm-nm" >&2
    exit 1
}
[[ -s "$KERNEL_OUT/kernel/Module.symvers" && -s "$KERNEL_OUT/vendor-modules/Module.symvers" ]] || {
    printf 'Both in-tree and vendor Module.symvers files are required\n' >&2
    exit 1
}

rm -rf "$S"
mkdir -p "$S"
cp -a "$P/vendor_boot/lib/modules/." "$S/"
cp -a "$P/vendor_dlkm/lib/modules/." "$S/"
cat "$KERNEL_OUT/kernel/Module.symvers" \
    "$KERNEL_OUT/vendor-modules/Module.symvers" > "$S/combined.symvers"
cat "$P/vendor_boot/lib/modules/modules.load" \
    "$P/vendor_dlkm/lib/modules/modules.load" > "$S/modules.load.normal"
# Recovery does not run normal's second-stage insmod service. The two
# recovery-first/normal-second overlap modules therefore load exactly once.
grep -vxF -f "$WORKSPACE/config/modules.recovery-second-overlap" \
    "$P/vendor_dlkm/lib/modules/modules.load" > "$S/recovery-second-stage.load"
cat "$P/vendor_boot/lib/modules/modules.load.recovery" \
    "$S/recovery-second-stage.load" > "$S/modules.load.recovery"

status=0
for profile in normal recovery; do
    printf '[RevenX symbols] Checking %s\n' "$profile"
    if ! NM="$CLANG_BIN/llvm-nm" python3 "$WORKSPACE/scripts/check_syms.py" \
        "$S/combined.symvers" "$S" "$S/modules.load.$profile" \
        > "$S/report-$profile.txt" 2>&1; then
        status=1
    fi
    tail -n 2 "$S/report-$profile.txt"
done
printf '[RevenX symbols] Checking stock-normal coverage\n'
if ! python3 "$WORKSPACE/scripts/check_stock_coverage.py" \
    "$WORKSPACE" "$MODULE_MANIFEST_DIR/modules.load"; then
    status=1
fi
exit "$status"
