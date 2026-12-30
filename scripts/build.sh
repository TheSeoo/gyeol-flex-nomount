#!/usr/bin/env bash
# Package unified Gyeol Flex (NoMount --global) flashable ZIP
# Enforces stealth & archive invariants (zero updateJson, zero system/, zero webroot/, zero .DS_Store).

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../UPSTREAM.env
. "${ROOT_DIR}/UPSTREAM.env"

DIST_DIR="${ROOT_DIR}/dist"
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

ZIP_NAME="GyeolFlex-NoMount-${VERSION_NAME}.zip"
ZIP_PATH="${DIST_DIR}/${ZIP_NAME}"

mkdir -p "$DIST_DIR"

# 1. Verify module.prop lineage & no updateJson
if grep -q '^updateJson=' "${ROOT_DIR}/module.prop"; then
    echo "ERROR: module.prop must not contain updateJson=" >&2
    exit 1
fi
if ! grep -q "^version=${VERSION_NAME}$" "${ROOT_DIR}/module.prop"; then
    echo "ERROR: module.prop version mismatch against UPSTREAM.env (${VERSION_NAME})" >&2
    exit 1
fi

# 2. Verify bundled font SHA-256
ACTUAL_FONT_SHA="$(shasum -a 256 "${ROOT_DIR}/assets/${BUNDLED_FONT_NAME}" | awk '{print $1}')"
if [ "$ACTUAL_FONT_SHA" != "$BUNDLED_FONT_SHA256" ]; then
    echo "ERROR: bundled font SHA-256 mismatch (got=${ACTUAL_FONT_SHA}, want=${BUNDLED_FONT_SHA256})" >&2
    exit 1
fi

# 3. Copy strictly runtime files into staging tree
mkdir -p "${STAGE_DIR}/META-INF/com/google/android" "${STAGE_DIR}/assets" "${STAGE_DIR}/bin" "${STAGE_DIR}/lib"
cp -f "${ROOT_DIR}/META-INF/com/google/android/update-binary" "${STAGE_DIR}/META-INF/com/google/android/"
cp -f "${ROOT_DIR}/META-INF/com/google/android/updater-script" "${STAGE_DIR}/META-INF/com/google/android/"
cp -f "${ROOT_DIR}/module.prop" \
      "${ROOT_DIR}/UPSTREAM.env" \
      "${ROOT_DIR}/config.default.cfg" \
      "${ROOT_DIR}/common.sh" \
      "${ROOT_DIR}/customize.sh" \
      "${ROOT_DIR}/post-fs-data.sh" \
      "${ROOT_DIR}/boot-completed.sh" \
      "${ROOT_DIR}/action.sh" \
      "${ROOT_DIR}/uninstall.sh" \
      "${ROOT_DIR}/LICENSE" \
      "${STAGE_DIR}/"
cp -f "${ROOT_DIR}/bin/gf-ctl" "${STAGE_DIR}/bin/"
cp -f "${ROOT_DIR}/lib/patch_font_xml.awk" "${STAGE_DIR}/lib/"
cp -f "${ROOT_DIR}/assets/${BUNDLED_FONT_NAME}" "${ROOT_DIR}/assets/LICENSE.txt" "${STAGE_DIR}/assets/"

# Mark skip_mount at package root so KernelSU/NoMount metamount never scans this module directly
: > "${STAGE_DIR}/skip_mount"

chmod 0755 \
    "${STAGE_DIR}/META-INF/com/google/android/update-binary" \
    "${STAGE_DIR}/customize.sh" \
    "${STAGE_DIR}/post-fs-data.sh" \
    "${STAGE_DIR}/boot-completed.sh" \
    "${STAGE_DIR}/action.sh" \
    "${STAGE_DIR}/uninstall.sh" \
    "${STAGE_DIR}/bin/gf-ctl"
chmod 0644 \
    "${STAGE_DIR}/META-INF/com/google/android/updater-script" \
    "${STAGE_DIR}/module.prop" \
    "${STAGE_DIR}/UPSTREAM.env" \
    "${STAGE_DIR}/config.default.cfg" \
    "${STAGE_DIR}/common.sh" \
    "${STAGE_DIR}/lib/patch_font_xml.awk" \
    "${STAGE_DIR}/LICENSE" \
    "${STAGE_DIR}/assets/${BUNDLED_FONT_NAME}" \
    "${STAGE_DIR}/assets/LICENSE.txt" \
    "${STAGE_DIR}/skip_mount"

# 4. Pack ZIP cleanly (no AppleDouble / .DS_Store)
rm -f "$ZIP_PATH"
(
    cd "$STAGE_DIR"
    COPYFILE_DISABLE=1 zip -r -9 -X "$ZIP_PATH" . -x '*.DS_Store' '__MACOSX/*'
)

# 5. Audit packaged ZIP contents
unzip -tq "$ZIP_PATH"
ZIP_LIST="$(unzip -Z1 "$ZIP_PATH")"
for forbidden in '^system/' '^product/' '^system_ext/' '^system\.prop$' '^webroot/' '\.DS_Store' '__MACOSX'; do
    if printf '%s\n' "$ZIP_LIST" | grep -qE "$forbidden"; then
        echo "ERROR: forbidden entry matching ${forbidden} found in ${ZIP_NAME}" >&2
        exit 1
    fi
done

if unzip -p "$ZIP_PATH" module.prop | grep -q '^updateJson='; then
    echo "ERROR: updateJson= present in packed module.prop" >&2
    exit 1
fi

ZIP_SHA="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"
echo "Built: ${ZIP_PATH}"
echo "SHA256: ${ZIP_SHA}"

# 6. Optional sync to personal fork archive (one ZIP per module)
if [ -n "${SYNC_DIR:-}" ]; then
    mkdir -p "$SYNC_DIR"
    find "$SYNC_DIR" -maxdepth 1 -type f -name 'GyeolFlex-NoMount-*.zip' ! -name "$ZIP_NAME" -delete
    cp -f "$ZIP_PATH" "${SYNC_DIR}/${ZIP_NAME}"
    cmp -s "$ZIP_PATH" "${SYNC_DIR}/${ZIP_NAME}"
    SYNC_SHA="$(shasum -a 256 "${SYNC_DIR}/${ZIP_NAME}" | awk '{print $1}')"
    if [ "$SYNC_SHA" != "$ZIP_SHA" ]; then
        echo "ERROR: synced ZIP SHA-256 mismatch!" >&2
        exit 1
    fi
    echo "Synced: ${SYNC_DIR}/${ZIP_NAME} (SHA256 verified)"
fi
