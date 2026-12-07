#!/usr/bin/env bash
# Rehearse the RevenX AK3 payloads against Infinity X images without flashing.
set -Eeuo pipefail

WORKSPACE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../config.sh
source "$WORKSPACE/config.sh"
BIN="$AK3_DIR/tools"
I="$HOME/infinity/out/target/product/xaga"
WORK="$OUT_DIR/aosp-validation"
MODULES="$WORK/modules"

for image in boot.img vendor_boot.img vendor_dlkm.img; do
    [[ -s "$I/$image" ]] || {
        printf 'Missing Infinity image: %s\n' "$I/$image" >&2
        exit 1
    }
done
for tool in magiskboot zstd busybox extract.erofs mkfs.erofs; do
    [[ -x "$BIN/$tool" ]] || {
        printf 'Missing AK3 tool: %s\n' "$BIN/$tool" >&2
        exit 1
    }
done
[[ -s "$OUT_DIR/module.tar.xz" ]] || {
    printf 'Run ./build.sh package first\n' >&2
    exit 1
}

rm -rf "$WORK"
mkdir -p "$MODULES" "$WORK/boot" "$WORK/vendor_boot" "$WORK/vendor_dlkm"
tar -xpf "$OUT_DIR/module.tar.xz" -C "$MODULES"

cd "$WORK/boot"
"$BIN/magiskboot" unpack -h "$I/boot.img" > unpack.log 2>&1 || true
[[ -s kernel ]]
extra_cmdline=clk_ignore_unused
if [[ "$BOOT_DEBUG" == "1" ]]; then
    extra_cmdline="$extra_cmdline enforcing=0 androidboot.selinux=permissive printk.devkmsg=on"
    [[ -f "$AK3_DIR/revenx-selinux-permissive" ]] || {
        printf 'Missing debug SELinux marker\n' >&2
        exit 1
    }
else
    [[ ! -e "$AK3_DIR/revenx-selinux-permissive" ]] || {
        printf 'VNL contains the debug SELinux marker\n' >&2
        exit 1
    }
fi
original_cmdline="$(sed -n 's/^cmdline=//p' cmdline.txt 2>/dev/null || sed -n 's/^cmdline=//p' header)"
if [[ -f cmdline.txt ]]; then
    printf '%s %s\n' "$original_cmdline" "$extra_cmdline" > cmdline.txt
else
    sed -i "s|^cmdline=.*|cmdline=$original_cmdline $extra_cmdline|" header
fi
"$BIN/zstd" -d -q --no-progress -o Image "$AK3_DIR/Image.zst"
"$BIN/magiskboot" compress=gzip Image Image.gz
cp -f Image.gz kernel
PATCHVBMETAFLAG=false "$BIN/magiskboot" repack "$I/boot.img" boot-new.img > repack.log 2>&1
[[ -s boot-new.img ]]

update_vendor_modules() (
    local archive="$1"
    local entries="$WORK/vendor-entries"
    cd "$MODULES/vendor_boot"
    "$BIN/busybox" cpio -t < "$archive" > "$entries"
    set --
    while IFS= read -r entry; do
        case "$entry" in
            lib/modules|lib/modules/*|./lib/modules|./lib/modules/*)
                set -- "$@" "rm ${entry#./}"
                ;;
        esac
    done < "$entries"
    set -- "$@" "mkdir 0755 lib/modules"
    for module in lib/modules/*; do
        [[ -f "$module" ]]
        set -- "$@" "add 0644 $module $module"
    done
    if [[ -f revenx-debug.sh ]]; then
        set -- "$@" "add 0755 revenx-debug.sh revenx-debug.sh"
    fi
    "$BIN/magiskboot" cpio "$archive" "$@"
)

cd "$WORK/vendor_boot"
"$BIN/magiskboot" unpack -h "$I/vendor_boot.img" > unpack.log 2>&1 || true
[[ -s dtb ]]
cp -f "$AK3_DIR/dt/dtb" dtb
updated=0
for ramdisk in vendor_ramdisk/*.cpio; do
    [[ -f "$ramdisk" ]] || continue
    # Infinity's recovery fragment has no lib/modules; only the shared platform
    # fragment needs replacement. Other failures are reported by later checks.
    "$BIN/magiskboot" cpio "$ramdisk" "exists lib/modules" >/dev/null 2>&1 || continue
    update_vendor_modules "$WORK/vendor_boot/$ramdisk" > "cpio-$updated.log" 2>&1
    "$BIN/magiskboot" compress=lz4_legacy "$ramdisk" "$ramdisk.lz4"
    mv -f "$ramdisk.lz4" "$ramdisk"
    updated=$((updated + 1))
done
[[ "$updated" -gt 0 ]]
PATCHVBMETAFLAG=false "$BIN/magiskboot" repack "$I/vendor_boot.img" vendor_boot-new.img > repack.log 2>&1
[[ -s vendor_boot-new.img ]]

cd "$WORK/vendor_dlkm"
"$BIN/extract.erofs" -i "$I/vendor_dlkm.img" -x -T8 -o extracted > extract.log 2>&1
rm -f extracted/vendor_dlkm/lib/modules/*
cp -a "$MODULES/vendor_dlkm/lib/modules/." extracted/vendor_dlkm/lib/modules/
cp -f "$AK3_DIR/config/vendor_dlkm_fs_config" extracted/config/vendor_dlkm_fs_config
cp -f "$AK3_DIR/config/vendor_dlkm_file_contexts" extracted/config/vendor_dlkm_file_contexts
"$BIN/mkfs.erofs" \
    --mount-point /vendor_dlkm \
    --fs-config-file extracted/config/vendor_dlkm_fs_config \
    --file-contexts extracted/config/vendor_dlkm_file_contexts \
    -z lz4 -b 4096 -C 262144 -T 1230768000 \
    vendor_dlkm-new.img extracted/vendor_dlkm > mkfs.log 2>&1
[[ -s vendor_dlkm-new.img ]]

check_size() {
    local new="$1"
    local original="$2"
    local new_size original_size
    new_size="$(stat -c %s "$new")"
    original_size="$(stat -c %s "$original")"
    [[ "$new_size" -le "$original_size" ]] || {
        printf 'Repacked image exceeds original: %s (%s > %s)\n' \
            "$new" "$new_size" "$original_size" >&2
        exit 1
    }
    printf '%s | %s bytes (original %s)\n' "$new" "$new_size" "$original_size"
}

check_size "$WORK/boot/boot-new.img" "$I/boot.img"
check_size "$WORK/vendor_boot/vendor_boot-new.img" "$I/vendor_boot.img"
check_size "$WORK/vendor_dlkm/vendor_dlkm-new.img" "$I/vendor_dlkm.img"

mkdir -p "$WORK/verify-boot" "$WORK/verify-vendor" "$WORK/verify-dlkm"
cd "$WORK/verify-boot"
"$BIN/magiskboot" unpack -h "$WORK/boot/boot-new.img" > unpack.log 2>&1 || true
cmp kernel "$WORK/boot/Image"
if [[ "$BOOT_DEBUG" == "1" ]]; then
    grep -q 'enforcing=0' header
    grep -q 'androidboot.selinux=permissive' header
    grep -q 'printk.devkmsg=on' header
else
    ! grep -q 'enforcing=0\|androidboot.selinux=permissive' header
fi
dtc -I dtb -O dts -o "$WORK/verify-boot/dtb.dts" "$AK3_DIR/dt/dtb" 2>/dev/null
if [[ "$BOOT_DEBUG" == "1" ]]; then
    grep -Eq 'enforcing[[:space:]]*=[[:space:]]*"?0"?' "$WORK/verify-boot/dtb.dts"
    grep -Eq 'androidboot.selinux[[:space:]]*=[[:space:]]*"permissive"' "$WORK/verify-boot/dtb.dts"
    grep -Eq 'printk.devkmsg[[:space:]]*=[[:space:]]*"on"' "$WORK/verify-boot/dtb.dts"
else
    ! grep -q 'enforcing=0\|androidboot.selinux=permissive' "$WORK/verify-boot/dtb.dts"
fi
cd "$WORK/verify-vendor"
"$BIN/magiskboot" unpack -h "$WORK/vendor_boot/vendor_boot-new.img" > unpack.log 2>&1 || true
cmp dtb "$AK3_DIR/dt/dtb"
actual_first=0
for ramdisk in vendor_ramdisk/*.cpio; do
    [[ -f "$ramdisk" ]] || continue
    "$BIN/magiskboot" cpio "$ramdisk" "exists lib/modules" >/dev/null 2>&1 || continue
    count="$("$BIN/busybox" cpio -t < "$ramdisk" | grep -c '^lib/modules/.*\.ko$')"
    actual_first=$((actual_first + count))
    if [[ "$BOOT_DEBUG" == "1" ]]; then
        "$BIN/magiskboot" cpio "$ramdisk" "exists revenx-debug.sh" >/dev/null 2>&1 || {
            printf 'Debug script missing from vendor_boot: %s\n' "$ramdisk" >&2
            exit 1
        }
    fi
done
expected_first="$(find "$MODULES/vendor_boot/lib/modules" -maxdepth 1 -name '*.ko' | wc -l)"
[[ "$actual_first" -eq "$expected_first" ]]
cd "$WORK/verify-dlkm"
"$BIN/extract.erofs" -i "$WORK/vendor_dlkm/vendor_dlkm-new.img" -x -T8 -o extracted > extract.log 2>&1
diff -rq "$MODULES/vendor_dlkm/lib/modules" \
    "$WORK/verify-dlkm/extracted/vendor_dlkm-new/lib/modules"

for firmware in gpueb sspm vcp; do
    cmp "$FIRMWARE_DIR/$firmware.img" "$AK3_DIR/firmware/$firmware.img"
done

printf 'vendor_boot modules: %s; vendor_dlkm modules verified byte-for-byte\n' "$actual_first"
printf 'DTB, kernel and %s firmware payloads verified; no partitions or device images were written.\n' \
    "$XAGA_VCP_FIRMWARE"
