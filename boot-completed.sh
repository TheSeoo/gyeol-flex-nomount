#!/system/bin/sh
# Gyeol Flex (NoMount --global) — boot-completed.sh
# Disarms the Bootloop Guard after Android finishes booting.

MODDIR="${0%/*}"
. "$MODDIR/common.sh"

ensure_state_dirs
echo "0" > "$COUNT_FILE" 2>/dev/null || true
log_msg "[boot-completed] boot succeeded -> boot_count reset to 0"
exit 0
