#!/system/bin/sh
# Gyeol Flex (NoMount --global) — customize.sh
# Template lineage: nongthaihoang/custom_font_installer (2025.10.1901 @ 1b9ba50)
# Runs during KernelSU / Magisk module installation.

SKIPUNZIP=0

. "$MODPATH/common.sh"

ui_print " "
ui_print "  Gyeol Flex (NoMount --global)"
ui_print "  5-Axis Variable Font (M3E)"
ui_print "  Base template: CFI 2025.10.1901 @ 1b9ba50"
ui_print " "

API="$(getprop ro.build.version.sdk 2>/dev/null || echo 0)"
[ -n "$API" ] || API=0
ui_print "- Android SDK: ${API} ($(getprop ro.build.version.release 2>/dev/null || echo unknown)) | ABI: $(getprop ro.product.cpu.abi 2>/dev/null || uname -m)"

if [ "$API" -gt 0 ] && [ "$API" -lt 31 ]; then
    abort "! Android 12 (API 31) or newer is required for variable font system injection."
fi

# Strip non-runtime development files if accidentally present
rm -rf "$MODPATH/.git" "$MODPATH/.github" "$MODPATH/scripts" "$MODPATH/dist" 2>/dev/null || true
rm -f "$MODPATH/.gitignore" "$MODPATH/README.md" "$MODPATH/README.ko.md" 2>/dev/null || true

# Check NoMount presence and --global capability
if nomount_is_disabled; then
    ui_print "! WARNING: NoMount metamodule is disabled or absent."
    ui_print "! Default mode is Stealth Standby (0 mounts, stock fonts remain active)."
    ui_print "! Enable NoMount or set ALLOW_KSU_FALLBACK = true in $CONF_FILE."
else
    NM_BIN="$(find_nm_bin || true)"
    if [ -n "$NM_BIN" ] && [ -x "$NM_BIN" ]; then
        if "$NM_BIN" --help 2>&1 | grep -q -- '--global'; then
            ui_print "- NoMount --global VFS engine detected: Zero-Mount stealth injection ready"
        else
            ui_print "! WARNING: Installed NoMount CLI does not advertise --global yet."
            ui_print "! Update NoMount to v2.4.1+ (--global) before rebooting, or injection will fail-closed."
        fi
    else
        ui_print "! WARNING: NoMount module directory found, but nm binary is missing."
    fi
fi

# Detect potentially conflicting font modules (do NOT delete other modules' files!)
CONFLICTS=""
for _m in /data/adb/modules/*; do
    [ -d "$_m" ] || continue
    _mid="${_m##*/}"
    [ "$_mid" = "$MOD_ID" ] && continue
    [ -f "${_m}/disable" ] || [ -f "${_m}/remove" ] && continue
    if [ -f "${_m}/system/etc/fonts.xml" ] || [ -f "${_m}/system/etc/font_fallback.xml" ] || [ -f "${_m}/product/etc/fonts_customization.xml" ]; then
        CONFLICTS="${CONFLICTS:+$CONFLICTS, }${_mid}"
    fi
done
if [ -n "$CONFLICTS" ]; then
    ui_print "! WARNING: Other active font module(s) detected: ${CONFLICTS}"
    ui_print "! Disable them in KernelSU Manager to prevent font XML conflicts."
fi

# Initialize root-only persistent state & config (preserves existing user config on upgrade)
ensure_state_dirs
if [ -f "$CONF_FILE" ]; then
    ui_print "- Preserving existing config: $CONF_FILE"
else
    ensure_default_config "$MODPATH"
    ui_print "- Created default config: $CONF_FILE"
fi
echo "0" > "$COUNT_FILE" 2>/dev/null || true

# Verify bundled/override font and stage initial patched XMLs + font
if ! select_active_font_source "$MODPATH"; then
    abort "! Valid GyeolFlex-Variable.ttf not found!"
fi
ui_print "- Active font source: ${ACTIVE_FONT_KIND} (${ACTIVE_FONT_SRC})"

if ! rebuild_staged_files "$MODPATH" "install"; then
    abort "! Failed to stage/validate patched ROM font XMLs. Check ${LOG_FILE}."
fi

FONT_CNT="$(awk -F'\t' '$1=="font"{n++} END{print n+0}' "${MODPATH}/staged/rules.tsv" 2>/dev/null || echo 0)"
XML_CNT="$(awk -F'\t' '$1=="xml"{n++} END{print n+0}' "${MODPATH}/staged/rules.tsv" 2>/dev/null || echo 0)"
ui_print "- Staged ${FONT_CNT} font target(s) + ${XML_CNT} XML target(s) in isolated staged/ dir"

# Set strict permissions
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/boot-completed.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/bin/gf-ctl" 0 0 0755
set_perm "$MODPATH/common.sh" 0 0 0644
set_perm "$MODPATH/lib/patch_font_xml.awk" 0 0 0644

# Re-sync staged file metadata after set_perm_recursive
while IFS='	' read -r _kind _vpath _rel _ref; do
    [ -n "$_rel" ] || continue
    sync_file_metadata "${MODPATH}/staged/${_rel}" "$_ref"
done < "${MODPATH}/staged/rules.tsv"

# Link CLI helper into /data/adb/ksu/bin
if [ -d "$KSU_BIN_DIR" ]; then
    ln -sf "/data/adb/modules/${MOD_ID}/bin/gf-ctl" "${KSU_BIN_DIR}/gf-ctl" 2>/dev/null || true
    ui_print "- Linked CLI: gf-ctl -> ${KSU_BIN_DIR}/gf-ctl"
fi

ui_print "- Stealth profile: 0 mounts, 0 /sdcard files, 0 GMS tampering, 0 system.prop"
ui_print "- Bootloop Guard: auto-disables after ${MAX_FAILED_BOOTS} incomplete boots"
ui_print "- Reboot to activate Gyeol Flex via NoMount --global."
