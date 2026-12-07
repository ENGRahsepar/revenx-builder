# shellcheck shell=bash
# RevenX AnyKernel3 packaging for xaga.

package_require_file() {
    [[ -f "$1" ]] || die "Missing build artifact: $1"
}

package_copy_modules() {
    local destination="$1"
    shift

    mkdir -p "$destination"
    local module
    for module in "$@"; do
        package_require_file "$KERNEL_OUT/dist/modules/$module"
        cp -p "$KERNEL_OUT/dist/modules/$module" "$destination/"
        "$CLANG_BIN/llvm-strip" --strip-debug "$destination/$module"
    done
}

package_run_depmod() {
    local depmod_root="$1"
    local metadata_dir="$depmod_root/lib/modules/0.0"

    cp -p "$KERNEL_OUT/kernel/modules.order" "$metadata_dir/"
    cp -p "$KERNEL_OUT/kernel/modules.builtin" "$metadata_dir/"
    cp -p "$KERNEL_OUT/kernel/modules.builtin.modinfo" "$metadata_dir/"
    depmod -b "$depmod_root" 0.0
    sed -i -e 's|\([^: ]*lib/modules/[^: ]*\)|/\1|g' "$metadata_dir/modules.dep"
    python3 "$WORKSPACE/scripts/module_graph.py" augment \
        "$metadata_dir/modules.dep" "$WORKSPACE/config/module-dependencies.txt"
}

package_depmod() {
    local depmod_root="$1"
    local output_dir="$2"
    local metadata_dir="$depmod_root/lib/modules/0.0"

    package_run_depmod "$depmod_root"
    cp -p "$metadata_dir/modules.alias" "$output_dir/"
    cp -p "$metadata_dir/modules.dep" "$output_dir/"
    cp -p "$metadata_dir/modules.softdep" "$output_dir/"
    cp -p "$metadata_dir/modules.symbols" "$output_dir/"
}

package_global_dependencies() {
    local stage="$1"
    local depmod_root="$stage/depmod_all"
    local depmod_dir="$depmod_root/lib/modules/0.0"

    mkdir -p "$depmod_dir"
    cp -p "$KERNEL_OUT/dist/modules/"*.ko "$depmod_dir/"
    package_run_depmod "$depmod_root"
}

package_filter_manifest() {
    local input="$1"
    local output="$2"

    python3 "$WORKSPACE/scripts/module_graph.py" resolve \
        "$KERNEL_OUT/dist/modules" "$input" \
        "$WORKSPACE/config/module-aliases.txt" > "$output"
}

package_first_stage() {
    local stage="$1"
    local payload="$stage/vendor_boot"
    local depmod_root="$stage/depmod_boot"
    local mods_dir="$payload/lib/modules"
    local depmod_dir="$depmod_root/lib/modules/0.0"
    local global_dep="$stage/depmod_all/lib/modules/0.0/modules.dep"
    local manifest="$stage/first-stage.list"
    local normal_seeds="$stage/vendor-boot.seeds"
    local recovery_seeds="$stage/recovery.seeds"
    local normal_load="$stage/modules.load.vendor_boot"
    local recovery_load="$stage/modules.load.recovery"
    local remaining="$stage/second-stage.list"
    local shared="$stage/first-stage-shared.list"
    local normal_selected="$stage/vendor-boot-selected.list"
    local recovery_selected="$stage/recovery-selected.list"
    local module name
    local -a modules

    package_filter_manifest \
        "$MODULE_MANIFEST_DIR/modules.load.vendor_boot" "$normal_seeds"
    package_filter_manifest \
        "$MODULE_MANIFEST_DIR/modules.load.recovery" "$recovery_seeds"
    package_filter_manifest \
        "$WORKSPACE/config/modules.normal-first-stage" \
        "$stage/normal-supplemental.seeds"
    # Recovery-first modules are omitted from the shared vendor_dlkm payload.
    # Keep their audited stock normal users available through normal vendor_boot.
    sort -u -o "$normal_seeds" \
        "$normal_seeds" "$stage/normal-supplemental.seeds"

    python3 "$WORKSPACE/scripts/module_graph.py" closure \
        "$global_dep" "$normal_seeds" > "$normal_load"
    python3 "$WORKSPACE/scripts/module_graph.py" closure \
        "$global_dep" "$recovery_seeds" > "$recovery_load"
    sort -u "$normal_load" "$recovery_load" > "$manifest"

    : > "$remaining"
    for module in "$KERNEL_OUT/dist/modules"/*.ko; do
        name="$(basename "$module")"
        if ! grep -qxF "$name" "$manifest"; then
            printf '%s\n' "$name" >> "$remaining"
        fi
    done

    # A provider needed by vendor_dlkm must be loaded in both boot modes.
    python3 "$WORKSPACE/scripts/module_graph.py" shared-providers \
        "$global_dep" "$manifest" "$remaining" > "$shared"
    sort -u "$normal_load" "$shared" > "$normal_selected"
    sort -u "$recovery_load" "$shared" > "$recovery_selected"
    python3 "$WORKSPACE/scripts/module_graph.py" order \
        "$global_dep" "$normal_selected" > "$normal_load"
    python3 "$WORKSPACE/scripts/module_graph.py" order \
        "$global_dep" "$recovery_selected" > "$recovery_load"

    # Recovery uses first-stage cleanup; normal mode must use second stage.
    # Keep the pair at the end so every consumer probes before cleanup.
    package_filter_manifest \
        "$WORKSPACE/config/modules.recovery-second-overlap" \
        "$stage/recovery-second-overlap.list"
    grep -vxF -f "$WORKSPACE/config/modules.recovery-second-overlap" \
        "$normal_load" > "$stage/normal-first-stage.filtered"
    mv "$stage/normal-first-stage.filtered" "$normal_load"
    grep -vxF -f "$WORKSPACE/config/modules.recovery-second-overlap" \
        "$recovery_load" > "$stage/recovery-first-stage.filtered"
    mv "$stage/recovery-first-stage.filtered" "$recovery_load"
    cat "$stage/recovery-second-overlap.list" >> "$recovery_load"
    sort -u "$normal_load" "$recovery_load" > "$manifest"

    mapfile -t modules < "$manifest"
    package_copy_modules "$mods_dir" "${modules[@]}"

    mkdir -p "$depmod_dir"
    cp -p "$mods_dir"/*.ko "$depmod_dir/"
    cp -p "$normal_load" "$mods_dir/modules.load"
    cp -p "$recovery_load" "$mods_dir/modules.load.recovery"
    package_depmod "$depmod_root" "$mods_dir"
    rm -rf "$depmod_root"
}

package_second_stage() {
    local stage="$1"
    local first_manifest="$stage/first-stage.list"
    local payload="$stage/vendor_dlkm"
    local depmod_root="$stage/depmod_dlkm"
    local mods_dir="$payload/lib/modules"
    local depmod_dir="$depmod_root/lib/modules/0.0"
    local remaining="$stage/second-stage.list"
    local deferred="$stage/deferred.list"
    local eager="$stage/second-stage-eager.list"
    local load_closure="$stage/second-stage-load.closure"
    local conflicts="$stage/deferred-conflicts.list"
    local module name
    local -a modules

    mkdir -p "$mods_dir" "$depmod_dir"
    : > "$remaining"
    for module in "$KERNEL_OUT/dist/modules"/*.ko; do
        name="$(basename "$module")"
        if ! grep -qxF "$name" "$first_manifest"; then
            printf '%s\n' "$name" >> "$remaining"
        fi
    done
    # The recovery-first/normal-second overlap intentionally has one file in
    # each payload, but is loaded only by normal's second-stage service.
    package_filter_manifest \
        "$WORKSPACE/config/modules.recovery-second-overlap" \
        "$stage/recovery-second-overlap.list"
    cat "$stage/recovery-second-overlap.list" >> "$remaining"
    sort -u -o "$remaining" "$remaining"

    package_filter_manifest \
        "$WORKSPACE/config/modules.deferred" "$deferred"
    while read -r name; do
        [[ -n "$name" ]] || continue
        grep -qxF "$name" "$remaining" || \
            die "Deferred module is not in vendor_dlkm: $name"
    done < "$deferred"

    : > "$eager"
    while read -r name; do
        [[ -n "$name" ]] || continue
        if ! grep -qxF "$name" "$deferred"; then
            printf '%s\n' "$name" >> "$eager"
        fi
    done < "$remaining"

    # Deferred files stay installed for the stock RC insmod actions.
    mapfile -t modules < "$remaining"
    package_copy_modules "$mods_dir" "${modules[@]}"
    cp -p "$mods_dir"/*.ko "$depmod_dir/"
    package_depmod "$depmod_root" "$mods_dir"

    # Do not let an eager consumer make modprobe load an RC-managed provider.
    python3 "$WORKSPACE/scripts/module_graph.py" closure \
        "$mods_dir/modules.dep" "$eager" > "$load_closure"
    grep -F -x -f "$deferred" "$load_closure" > "$conflicts" || true
    if [[ -s "$conflicts" ]]; then
        die "Eager modules depend on deferred modules: $(tr '\n' ' ' < "$conflicts")"
    fi
    python3 "$WORKSPACE/scripts/module_graph.py" order \
        "$mods_dir/modules.dep" "$load_closure" > "$mods_dir/modules.load"
    grep -vxF -f "$WORKSPACE/config/modules.recovery-second-overlap" \
        "$mods_dir/modules.load" > "$stage/second-stage-ordered.load"
    mv "$stage/second-stage-ordered.load" "$mods_dir/modules.load"
    cat "$stage/recovery-second-overlap.list" >> "$mods_dir/modules.load"
    rm -rf "$depmod_root"

    cat > "$AK3_DIR/config/vendor_dlkm_fs_config" <<'EOF'
/ 0 0 0755
/lost+found 0 0 0755
vendor_dlkm 0 0 0755
vendor_dlkm/etc 0 0 0755
vendor_dlkm/etc/NOTICE.xml.gz 0 0 0644
vendor_dlkm/etc/build.prop 0 0 0644
vendor_dlkm/etc/fs_config_dirs 0 0 0644
vendor_dlkm/etc/fs_config_files 0 0 0644
vendor_dlkm/lib 0 0 0755
vendor_dlkm/lib/modules 0 0 0755
EOF

    cat > "$AK3_DIR/config/vendor_dlkm_file_contexts" <<'EOF'
/ u:object_r:vendor_file:s0
/vendor_dlkm/etc(/.*)? u:object_r:vendor_configs_file:s0
/vendor_dlkm(/.*)? u:object_r:vendor_file:s0
EOF

    for module in "$mods_dir"/*; do
        name="$(basename "$module")"
        printf 'vendor_dlkm/lib/modules/%s 0 0 0644\n' "$name" >> "$AK3_DIR/config/vendor_dlkm_fs_config"
    done
}

package_revenx() {
    local stage="$OUT_DIR/packaging"
    local package_out="$OUT_DIR/$PACKAGE_NAME"

    package_require_file "$KERNEL_OUT/dist/Image.gz"
    package_require_file "$KERNEL_OUT/kernel/arch/arm64/boot/Image"
    package_require_file "$KERNEL_OUT/dtb/xaga.dtb"

    rm -rf "$stage"
    mkdir -p "$stage" "$AK3_DIR/config" "$AK3_DIR/dt"

    package_global_dependencies "$stage"
    package_first_stage "$stage"
    package_second_stage "$stage"
    rm -rf "$stage/depmod_all"

    rm -f "$AK3_DIR/revenx-selinux-permissive"
    if [[ "$BOOT_DEBUG" == "1" ]]; then
        package_require_file "$WORKSPACE/scripts/revenx-debug.sh"
        cp -fp "$WORKSPACE/scripts/revenx-debug.sh" "$stage/vendor_boot/revenx-debug.sh"
        : > "$AK3_DIR/revenx-selinux-permissive"
    fi

    rm -rf "$AK3_DIR/firmware"
    mkdir -p "$AK3_DIR/firmware"
    for firmware in gpueb sspm vcp; do
        package_require_file "$FIRMWARE_DIR/$firmware.img"
        cp -fp "$FIRMWARE_DIR/$firmware.img" "$AK3_DIR/firmware/"
    done
    printf '%s\n' "$XAGA_VCP_FIRMWARE" > "$AK3_DIR/firmware/profile"

    tar -C "$stage" -cvpf - vendor_boot vendor_dlkm | xz -9e -T0 > "$OUT_DIR/module.tar.xz"
    cp -fp "$OUT_DIR/module.tar.xz" "$AK3_DIR/"

    cp -fp "$KERNEL_OUT/dtb/xaga.dtb" "$AK3_DIR/dt/dtb"
    cp -fp "$STOCK_DTBO" "$AK3_DIR/dt/dtbo.img"

    zstd -q -19 -T"$JOBS" -f "$KERNEL_OUT/kernel/arch/arm64/boot/Image" \
        -o "$AK3_DIR/Image.zst"
    (cd "$AK3_DIR" && sha256sum Image.zst > Image.zst.sha256)

    sed -i "s|^kernel.string=.*|kernel.string=$KERNEL_NAME $KERNEL_VERSION for xaga by ENGRahsepar|" \
        "$AK3_DIR/anykernel.sh"

    (
        cd "$AK3_DIR"
        rm -f "$package_out"
        zip -q -r9 "$package_out" . -x '.git/*' 'README.md'
        (cd "$OUT_DIR" && sha256sum "$(basename "$package_out")" > SHA256SUMS)
    )

    log "Package created: $package_out"
}
