#!/system/bin/sh
# Gyeol Flex (NoMount --global) — post-fs-data.sh
# Runs before Zygote and nomount/metamount.sh.
# Responsibilities:
#   1. Bootloop Guard (auto-disables after 2 consecutive incomplete boots; ignores charger boot)
#   2. Detect ROM OTA / config.cfg / font.ttf changes and auto-rebuild staged XMLs before Zygote starts
#   3. Ensure NoMount kernel driver is initialized
#   4. Inject all font + XML rules via `nm rule add --global` (fail-closed; never falls back to non-global)
# Zero /dev/kmsg output, zero resetprop, zero bind/overlay mounts.

MODDIR="${0%/*}"
PROP_FILE="${MODDIR}/module.prop"

. "$MODDIR/common.sh"

ensure_state_dirs
load_config "$MODDIR"

# 1. Bootloop Guard (skip offline charger boot)
if ! is_charging_boot; then
    COUNT=0
    if [ -f "$COUNT_FILE" ]; then
        RAW_COUNT="$(tr -cd '0-9' < "$COUNT_FILE" 2>/dev/null || true)"
        [ -n "$RAW_COUNT" ] && COUNT="$RAW_COUNT"
    fi

    NEXT_COUNT=$((COUNT + 1))
    if [ "$NEXT_COUNT" -gt "$MAX_FAILED_BOOTS" ]; then
        log_msg "[post-fs-data] BOOTLOOP GUARD TRIPPED (count=${NEXT_COUNT} > ${MAX_FAILED_BOOTS}) -> disabling module"
        touch "${MODDIR}/disable"
        rm -rf "${MODDIR}/system" "${MODDIR}/product" "${MODDIR}/system_ext" 2>/dev/null || true
        : > "${MODDIR}/skip_mount"
        echo "0" > "$COUNT_FILE" 2>/dev/null || true
        set_module_desc "$PROP_FILE" "[Bootloop Guard Tripped]"
        exit 0
    fi

    echo "$NEXT_COUNT" > "$COUNT_FILE" 2>/dev/null || true
    log_msg "[post-fs-data] armed boot_count=${NEXT_COUNT}/${MAX_FAILED_BOOTS}"
fi

# 2. Check if staged files need rebuild (first boot, ROM OTA update, config edit, or font override change)
NEED_REBUILD=0
if [ ! -s "${MODDIR}/staged/rules.tsv" ]; then
    NEED_REBUILD=1
else
    while IFS='	' read -r _k _vp _rel _rf; do
        [ -n "$_rel" ] || continue
        if [ ! -f "${MODDIR}/staged/${_rel}" ]; then
            NEED_REBUILD=1
            break
        fi
    done < "${MODDIR}/staged/rules.tsv"
fi

if [ "$NEED_REBUILD" -eq 0 ]; then
    CUR_SIG="$(compute_environment_signature "$MODDIR" "live" 2>/dev/null || true)"
    OLD_SIG="$(cat "$SIG_FILE" 2>/dev/null || true)"
    if [ -z "$CUR_SIG" ] || [ "$CUR_SIG" != "$OLD_SIG" ]; then
        log_msg "[post-fs-data] environment signature changed (ROM OTA or config/font update) -> rebuilding staged files"
        NEED_REBUILD=1
    fi
fi

if [ "$NEED_REBUILD" -eq 1 ]; then
    if ! rebuild_staged_files "$MODDIR" "preboot"; then
        log_msg "[post-fs-data] rebuild failed -> skipping injection safely (stock fonts active)"
        rm -rf "${MODDIR}/system" "${MODDIR}/product" "${MODDIR}/system_ext" 2>/dev/null || true
        : > "${MODDIR}/skip_mount"
        set_module_desc "$PROP_FILE" "[Skipped: Rebuild Failed]"
        exit 0
    fi
fi

# 3. Handle NoMount disabled / absent (e.g. Built-in GKI mode without NoMount)
if nomount_is_disabled; then
    if [ "$CFG_ALLOW_KSU_FALLBACK" = "true" ]; then
        if stage_ksu_fallback_partitions "$MODDIR"; then
            log_msg "[post-fs-data] NoMount disabled -> KSU fallback mount staged (ALLOW_KSU_FALLBACK=true)"
            set_module_desc "$PROP_FILE" "[KSU Fallback]"
        else
            rm -rf "${MODDIR}/system" "${MODDIR}/product" "${MODDIR}/system_ext" 2>/dev/null || true
            : > "${MODDIR}/skip_mount"
            set_module_desc "$PROP_FILE" "[Standby: Fallback Error]"
        fi
    else
        rm -rf "${MODDIR}/system" "${MODDIR}/product" "${MODDIR}/system_ext" 2>/dev/null || true
        : > "${MODDIR}/skip_mount"
        log_msg "[post-fs-data] NoMount disabled -> Stealth Standby (0 mounts, stock fonts active)"
        set_module_desc "$PROP_FILE" "[Standby: NoMount Off]"
    fi
    exit 0
fi

# 4. Ensure NoMount kernel driver is live before injecting --global rules
NM_BIN="$(find_nm_bin || true)"
if [ -z "$NM_BIN" ] || [ ! -x "$NM_BIN" ]; then
    log_msg "[post-fs-data] nm binary not found -> skipping safely"
    set_module_desc "$PROP_FILE" "[Standby: nm Missing]"
    exit 0
fi

if ! "$NM_BIN" version >/dev/null 2>&1; then
    if [ -f "${NOMOUNT_MOD}/post-fs-data.sh" ]; then
        log_msg "[post-fs-data] NoMount driver not live yet -> invoking nomount/post-fs-data.sh"
        sh "${NOMOUNT_MOD}/post-fs-data.sh" >/dev/null 2>&1 || true
    fi
fi

NM_VER="$("$NM_BIN" version 2>/dev/null | tr -d '\r\n')"
if [ -z "$NM_VER" ]; then
    log_msg "[post-fs-data] NoMount driver unavailable -> skipping safely"
    set_module_desc "$PROP_FILE" "[Standby: Driver Unavailable]"
    exit 0
fi

# 5. Inject all font + XML rules via NoMount --global (FAIL-CLOSED: never fall back to non-global!)
select_active_font_source "$MODDIR" >/dev/null 2>&1 || true
if apply_nomount_global_rules "$MODDIR" "$NM_BIN"; then
    _fc="$(awk -F'\t' '$1=="font"{n++} END{print n+0}' "${MODDIR}/staged/rules.tsv" 2>/dev/null || echo 0)"
    _xc="$(awk -F'\t' '$1=="xml"{n++} END{print n+0}' "${MODDIR}/staged/rules.tsv" 2>/dev/null || echo 0)"
    log_msg "[post-fs-data] ACTIVE: nm=${NM_VER} mode=global fonts=${_fc} xmls=${_xc} src=${ACTIVE_FONT_KIND:-bundled}"
    set_module_desc "$PROP_FILE" "[Active: NoMount --global | ${_fc}f/${_xc}x]"
else
    log_msg "[post-fs-data] FAIL-CLOSED: NoMount --global injection failed -> rolled back cleanly"
    set_module_desc "$PROP_FILE" "[Skipped: --global Failed]"
fi

exit 0
