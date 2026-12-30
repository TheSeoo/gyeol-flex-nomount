#!/system/bin/sh
# Gyeol Flex (NoMount --global) — uninstall.sh
# Cleans CLI symlink and private state directory cleanly on uninstall.

MODDIR="${0%/*}"
. "$MODDIR/common.sh"

if ! nomount_is_disabled; then
    NM_BIN="$(find_nm_bin || true)"
    if [ -n "$NM_BIN" ] && [ -x "$NM_BIN" ] && "$NM_BIN" version >/dev/null 2>&1; then
        rollback_nomount_rules "$MODDIR" "$NM_BIN"
    fi
fi

rm -f "${KSU_BIN_DIR}/gf-ctl" 2>/dev/null || true
rm -rf "$STATE_DIR" 2>/dev/null || true
exit 0
