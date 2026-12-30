#!/system/bin/sh
# Gyeol Flex (NoMount --global) — action.sh
# Triggered from KernelSU Manager's Action button.

MODDIR="${0%/*}"
if [ -x "${MODDIR}/bin/gf-ctl" ]; then
    exec sh "${MODDIR}/bin/gf-ctl" action
fi
echo "gf-ctl missing in ${MODDIR}/bin"
exit 1
