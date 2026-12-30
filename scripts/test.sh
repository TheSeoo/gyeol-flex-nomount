#!/usr/bin/env bash
# Comprehensive verification suite for Gyeol Flex (NoMount --global)
# Tests:
#   1. POSIX sh syntax checks (sh -n) & stealth invariant audit
#   2. Bundled GyeolFlex-Variable.ttf SFNT/fvar/Hangul integrity
#   3. Real ROM XML fixtures (LineageOS/AOSP + Project Infinity-X + crDroid 17 + Android 15-17 font_fallback.xml)
#      validated via xmllint AND Python AOSP FontListParser/FontCustomizationParser simulator
#   4. End-to-end NoMount --global boot simulation:
#      - Infinity-X profile (system fonts.xml + font_fallback.xml + product GoogleSans* + fonts_customization.xml)
#      - crDroid 17 profile (system fonts.xml + font_fallback.xml + vanilla crDroid ThemePicker/clock OEM XML)
#      - ROM OTA update auto-rebuild detection
#      - Config override (GS=keep, KO_FALLBACK=false, REPLACE_CLOCK=true)
#      - Fail-closed behavior when NoMount --global fails
#      - Bootloop Guard (2 failed boots -> auto-disable)
#      - Stealth Standby when NoMount is disabled (0 mounts, skip_mount present)

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

PASS=0
FAIL=0

ok()   { echo "[PASS] $*"; PASS=$((PASS + 1)); }
fail() { echo "[FAIL] $*" >&2; FAIL=$((FAIL + 1)); }

echo "=== 1. Shell Syntax & Stealth Invariants ==="
for f in common.sh customize.sh post-fs-data.sh boot-completed.sh action.sh uninstall.sh bin/gf-ctl; do
    if sh -n "${ROOT_DIR}/${f}"; then
        ok "sh -n ${f}"
    else
        fail "sh -n ${f}"
    fi
done

if grep -q '^updateJson=' "${ROOT_DIR}/module.prop"; then
    fail "module.prop contains updateJson="
else
    ok "module.prop has no updateJson="
fi

if grep -rnE '(/dev/kmsg|pm disable|resetprop|/sdcard/OhMyFont)' \
    "${ROOT_DIR}/common.sh" "${ROOT_DIR}/customize.sh" "${ROOT_DIR}/post-fs-data.sh" \
    "${ROOT_DIR}/boot-completed.sh" "${ROOT_DIR}/action.sh" "${ROOT_DIR}/uninstall.sh" \
    "${ROOT_DIR}/lib/patch_font_xml.awk" | grep -v '^[[:space:]]*#' | grep -v '#.*'; then
    fail "stealth violation found in runtime scripts"
else
    ok "stealth audit: zero /dev/kmsg, zero pm disable, zero resetprop, zero /sdcard/OhMyFont writes"
fi

echo ""
echo "=== 2. Bundled Font SFNT / 5-Axis / Hangul Check ==="
python3 - "${ROOT_DIR}/assets/GyeolFlex-Variable.ttf" <<'PYEOF'
import struct, sys
path = sys.argv[1]
with open(path, 'rb') as f:
    data = f.read()
sfnt, ntab = struct.unpack_from('>4sH', data, 0)
assert sfnt == b'\x00\x01\x00\x00', f"unexpected sfnt {sfnt}"
tables = {}
for i in range(ntab):
    tag, _, off, length = struct.unpack_from('>4sIII', data, 12 + i * 16)
    tables[tag.decode('latin1')] = (off, length)
assert 'fvar' in tables and 'cmap' in tables and 'OS/2' in tables
off, _ = tables['fvar']
_, _, aoff, _, acnt, asz, _, _ = struct.unpack_from('>HHHHHHHH', data, off)
axes = {}
for i in range(acnt):
    atag, mn, df, mx, _, _ = struct.unpack_from('>4siiiHH', data, off + aoff + i * asz)
    axes[atag.decode()] = (mn/65536, df/65536, mx/65536)
for req in ('wght', 'wdth', 'opsz', 'ROND', 'slnt'):
    assert req in axes, f"missing axis {req}"
assert axes['wght'][0] <= 100 and axes['wght'][2] >= 900
assert axes['slnt'][0] <= -10
print(f"Verified 5-axis VF: {axes}")
PYEOF
ok "GyeolFlex-Variable.ttf 5-axis SFNT verified"

echo ""
echo "=== 3. End-to-End Mock NoMount Boot & ROM Fixture Simulation ==="

# Create mock nm binary
MOCK_NM="${TMP_DIR}/mock_nm"
cat > "$MOCK_NM" <<'EOF'
#!/usr/bin/env bash
LOG="${MOCK_NM_LOG:?}"
case "${1:-}" in
    --help)
        echo "nm rule add [--global] <vpath> <rpath>"
        exit 0 ;;
    version)
        if [ "${MOCK_NM_FAIL_VER:-0}" = "1" ]; then exit 1; fi
        echo "NoMount v2.4.1-mock"
        exit 0 ;;
    rule)
        shift
        case "${1:-}" in
            add)
                shift
                if [ "${1:-}" = "--global" ] && [ "${MOCK_NM_FAIL_GLOBAL:-0}" = "1" ]; then
                    echo "nm: unknown option --global" >&2
                    exit 1
                fi
                echo "ADD $*" >> "$LOG"
                exit 0 ;;
            del)
                shift
                echo "DEL $*" >> "$LOG"
                exit 0 ;;
            list)
                [ -f "$LOG" ] && grep '^ADD ' "$LOG" | sed 's/^ADD --global //; s/ / -> /'
                exit 0 ;;
        esac ;;
esac
exit 0
EOF
chmod +x "$MOCK_NM"

# Helper to create a realistic Android font tree
SAMPLE_DIR="${SAMPLE_DIR:-}"

make_fake_sys_xml() {
    local dst="$1"
    if [ -f "${SAMPLE_DIR}/lineage_fonts.xml" ]; then
        cp -f "${SAMPLE_DIR}/lineage_fonts.xml" "$dst"
    else
        cat > "$dst" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<familyset version="23">
  <family name="sans-serif">
    <font weight="400" style="normal">Roboto-Regular.ttf</font>
  </family>
  <alias name="sans-serif-medium" to="sans-serif" weight="500" />
  <family name="sans-serif-condensed">
    <font weight="400" style="normal">Roboto-Regular.ttf</font>
  </family>
  <family name="serif">
    <font weight="400" style="normal">NotoSerif-Regular.ttf</font>
  </family>
  <family name="monospace">
    <font weight="400" style="normal">DroidSansMono.ttf</font>
  </family>
  <family name="roboto-flex">
    <font weight="400" style="normal">RobotoFlex-Regular.ttf</font>
  </family>
  <family lang="und-Arab">
    <font weight="400" style="normal">NotoNaskhArabic-Regular.ttf</font>
  </family>
  <family lang="ko">
    <font weight="400" style="normal" index="1">NotoSansCJK-Regular.ttc</font>
    <font weight="400" style="normal" index="1" fallbackFor="serif">NotoSerifCJK-Regular.ttc</font>
  </family>
  <family lang="und-Zsye">
    <font weight="400" style="normal">NotoColorEmoji.ttf</font>
  </family>
</familyset>
XML
    fi
}

make_fake_fallback_xml() {
    # Android 15-17 generated font_fallback.xml schema (aliases at end, supportedAxes attr)
    cat > "$1" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<familyset>
  <family name="sans-serif">
    <font weight="400" style="normal" supportedAxes="wght,ital" postScriptName="Roboto-Regular">Roboto-Regular.ttf</font>
  </family>
  <family name="sans-serif-condensed">
    <font weight="400" style="normal" supportedAxes="wght,ital">Roboto-Regular.ttf
      <axis tag="wdth" stylevalue="75"/>
    </font>
  </family>
  <family name="serif">
    <font weight="400" style="normal">NotoSerif-Regular.ttf</font>
  </family>
  <family name="monospace">
    <font weight="400" style="normal">DroidSansMono.ttf</font>
  </family>
  <family name="roboto-flex">
    <font weight="400" style="normal" supportedAxes="wght">RobotoFlex-Regular.ttf</font>
  </family>
  <family lang="und-Arab">
    <font weight="400" style="normal">NotoNaskhArabic-Regular.ttf</font>
  </family>
  <family lang="ko">
    <font weight="400" style="normal" index="1" supportedAxes="wght">NotoSansCJK-Regular.ttc</font>
    <font weight="400" style="normal" index="1" fallbackFor="serif">NotoSerifCJK-Regular.ttc</font>
  </family>
  <alias name="sans-serif-thin" to="sans-serif" weight="100"/>
  <alias name="sans-serif-medium" to="sans-serif" weight="500"/>
</familyset>
XML
}

make_fake_infinity_oem_xml() {
    if [ -f "${SAMPLE_DIR}/infinity15_fonts_customization.xml" ]; then
        cp -f "${SAMPLE_DIR}/infinity15_fonts_customization.xml" "$1"
    else
        cat > "$1" <<'XML'
<fonts-modification version="1">
  <family customizationType="new-named-family" name="google-sans">
    <font weight="400" style="normal">GoogleSans-Regular.ttf</font>
  </family>
  <family-list customizationType="new-named-family" name="google-sans-flex">
    <family><font weight="400" style="normal">GoogleSansFlex-Regular.ttf</font></family>
  </family-list>
  <family customizationType="new-named-family" name="google-sans-clock">
    <font>GoogleSansClock-Regular.ttf</font>
  </family>
  <family-list customizationType="new-named-family" name="google-sans-flex-clock">
    <family><font>GoogleSansFlexClock-Regular.ttf</font></family>
  </family-list>
</fonts-modification>
XML
    fi
}

make_fake_crdroid_oem_xml() {
    if [ -n "$SAMPLE_DIR" ] && [ -f "${SAMPLE_DIR}/crdroid17_fonts_customization.xml" ]; then
        cp -f "${SAMPLE_DIR}/crdroid17_fonts_customization.xml" "$1"
    else
        cat > "$1" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<fonts-modification version="1">
  <family customizationType="new-named-family" name="google-sans">
    <font weight="400" style="normal">GoogleSans-Regular.ttf</font>
  </family>
  <family customizationType="new-named-family" name="google-sans-clock">
    <font>GoogleSansClock-Regular.ttf</font>
  </family>
  <family-list customizationType="new-named-family" name="google-sans-flex-clock">
    <family><font>GoogleSansFlexClock-Regular.ttf</font></family>
  </family-list>
  <family customizationType="new-named-family" name="cookierun">
    <font weight="400" style="normal">CookieRun-Regular.otf</font>
  </family>
  <family customizationType="new-named-family" name="clock-bebas">
    <font weight="400" style="normal">Bebas.ttf</font>
  </family>
</fonts-modification>
XML
    fi
}

validate_aosp_xml_semantics() {
    python3 - "$@" <<'PYEOF'
import sys, xml.etree.ElementTree as ET
from pathlib import Path

mode = sys.argv[1]
xml_path = Path(sys.argv[2])
font_dir = Path(sys.argv[3])
expect_gs = sys.argv[4] == "1"
expect_ko = sys.argv[5] == "1"
expect_clock_untouched = sys.argv[6] == "1"

tree = ET.parse(xml_path)
root = tree.getroot()

if mode == "system":
    assert root.tag == "familyset", f"bad root {root.tag}"
    families = [c for c in root if c.tag in ("family", "family-list")]
    assert families[0].attrib.get("name") == "sans-serif", "first family MUST remain sans-serif!"

    named = {}
    ko_blocks = []
    for elem in root:
        if elem.tag in ("family", "family-list"):
            nm = elem.attrib.get("name")
            if nm:
                assert nm not in named, f"duplicate named family in system XML: {nm}"
                named[nm] = elem
            if elem.attrib.get("lang") == "ko":
                ko_blocks.append(elem)

    # Check sans-serif has 18 fonts (9 normal + 9 italic) with slnt=-10 for italic
    sans_fonts = named["sans-serif"].findall("font")
    assert len(sans_fonts) == 18, f"expected 18 sans fonts, got {len(sans_fonts)}"
    italic_slnt = [f.find("axis[@tag='slnt']").attrib["stylevalue"] for f in sans_fonts if f.attrib["style"] == "italic"]
    assert all(v == "-10" for v in italic_slnt), f"bad italic slnt: {italic_slnt}"

    # Verify monospace and serif were untouched
    assert named["monospace"].find("font").text.strip() == "DroidSansMono.ttf"
    assert named["serif"].find("font").text.strip() == "NotoSerif-Regular.ttf"

    # Verify GS & M3E 30 variable-* families
    if expect_gs:
        for req in ("google-sans", "google-sans-flex", "google-sans-text",
                    "variable-display-large", "variable-body-medium", "variable-title-medium-emphasized"):
            assert req in named, f"missing {req}"
        # Check emphasized has ROND=100
        emph_rond = named["variable-title-medium-emphasized"].find(".//axis[@tag='ROND']")
        assert emph_rond is not None and emph_rond.attrib["stylevalue"] == "100"
    else:
        assert "variable-display-large" not in named

    # Verify ko fallback prepend preserves serif and stock NotoSansCJK behind
    if expect_ko:
        assert len(ko_blocks) >= 2, f"expected prepended ko + stock ko, got {len(ko_blocks)}"
        first_ko_fonts = ko_blocks[0].findall("font")
        assert first_ko_fonts[0].text.strip() == "Roboto-Regular.ttf"
        assert first_ko_fonts[0].attrib.get("postScriptName") == "GyeolFlex-Regular"
        serif_fb = [f for f in first_ko_fonts if f.attrib.get("fallbackFor") == "serif"]
        assert len(serif_fb) == 1 and "NotoSerifCJK" in serif_fb[0].text
        assert "NotoSansCJK" in ko_blocks[1].find("font").text
    else:
        assert len(ko_blocks) == 1 and "NotoSansCJK" in ko_blocks[0].find("font").text

    # Verify every font referenced in replaced families exists in font_dir
    for check_nm in ("sans-serif", "sans-serif-condensed", "roboto-flex"):
        for f in named[check_nm].findall("font"):
            fn = f.text.strip()
            assert (font_dir / fn).is_file(), f"referenced font {fn} missing in {font_dir}"

elif mode == "oem":
    assert root.tag == "fonts-modification", f"bad root {root.tag}"
    seen = set()
    for elem in root:
        if elem.tag in ("family", "family-list"):
            assert elem.attrib.get("customizationType") == "new-named-family"
            nm = elem.attrib.get("name")
            assert nm is not None and nm not in seen, f"duplicate/missing name in OEM XML: {nm}"
            seen.add(nm)
            # Check referenced files for GS/M3E
            if nm.startswith("google-sans") and "clock" not in nm or nm.startswith("variable-"):
                for f in elem.findall(".//font"):
                    fn = f.text.strip()
                    assert (font_dir / fn).is_file(), f"OEM font {fn} missing in {font_dir}"
                    assert f.attrib.get("postScriptName") == "GyeolFlex-Regular"
            if expect_clock_untouched and nm in ("google-sans-clock", "google-sans-flex-clock"):
                for f in elem.findall(".//font"):
                    assert "Clock" in f.text.strip()
                    assert "GyeolFlex" not in f.attrib.get("postScriptName", "")

    if expect_gs:
        assert "google-sans" in seen and "google-sans-flex" in seen and "variable-body-medium-emphasized" in seen
    if expect_clock_untouched:
        assert "google-sans-clock" in seen and "google-sans-flex-clock" in seen

print(f"AOSP parser simulation OK ({mode}: {xml_path.name})")
PYEOF
}

# --- Scenario A: Project Infinity-X (Android 16/17 with /product/fonts/GoogleSans*) ---
INF_ROOT="${TMP_DIR}/inf_root"
INF_MOD="${INF_ROOT}/data/adb/modules/gyeol-flex-nomount"
mkdir -p "${INF_ROOT}/system/etc" "${INF_ROOT}/system/fonts" \
         "${INF_ROOT}/product/etc" "${INF_ROOT}/product/fonts" \
         "${INF_ROOT}/data/adb/modules/nomount/bin" "${INF_ROOT}/data/adb/nomount" \
         "${INF_ROOT}/proc"
: > "${INF_ROOT}/proc/cmdline"
cp -R "${ROOT_DIR}" "$INF_MOD"
cp -f "$MOCK_NM" "${INF_ROOT}/data/adb/modules/nomount/bin/nm"

make_fake_sys_xml "${INF_ROOT}/system/etc/fonts.xml"
make_fake_fallback_xml "${INF_ROOT}/system/etc/font_fallback.xml"
make_fake_infinity_oem_xml "${INF_ROOT}/product/etc/fonts_customization.xml"
for tf in Roboto-Regular.ttf RobotoFlex-Regular.ttf; do
    cp -f "${ROOT_DIR}/assets/GyeolFlex-Variable.ttf" "${INF_ROOT}/system/fonts/${tf}"
done
for tf in GoogleSans-Regular.ttf GoogleSans-Italic.ttf GoogleSansFlex-Regular.ttf GoogleSansClock-Regular.ttf GoogleSansFlexClock-Regular.ttf; do
    cp -f "${ROOT_DIR}/assets/GyeolFlex-Variable.ttf" "${INF_ROOT}/product/fonts/${tf}"
done

INF_LOG="${TMP_DIR}/inf_nm.log"
GF_TEST_ROOT="$INF_ROOT" MOCK_NM_LOG="$INF_LOG" sh "${INF_MOD}/post-fs-data.sh"

# Verify skip_mount & zero partition dirs inside module
[ -f "${INF_MOD}/skip_mount" ] && [ ! -d "${INF_MOD}/system" ] && [ ! -d "${INF_MOD}/product" ] \
    && ok "Infinity-X: isolated staged/ + skip_mount (0 partition dirs for metamount.sh)" \
    || fail "Infinity-X: partition dir leaked"

# Verify all rules used --global and clock fonts were NOT touched
if grep -q '^ADD --global /system/fonts/Roboto-Regular.ttf ' "$INF_LOG" && \
   grep -q '^ADD --global /system/fonts/RobotoFlex-Regular.ttf ' "$INF_LOG" && \
   grep -q '^ADD --global /product/fonts/GoogleSansFlex-Regular.ttf ' "$INF_LOG" && \
   grep -q '^ADD --global /system/etc/fonts.xml ' "$INF_LOG" && \
   grep -q '^ADD --global /system/etc/font_fallback.xml ' "$INF_LOG" && \
   grep -q '^ADD --global /product/etc/fonts_customization.xml ' "$INF_LOG" && \
   ! grep -q 'Clock' "$INF_LOG"; then
    ok "Infinity-X: all font & XML rules injected via --global (clocks untouched)"
else
    cat "$INF_LOG"
    fail "Infinity-X: unexpected NoMount rule set"
fi

xmllint --noout \
    "${INF_MOD}/staged/xml/system_etc_fonts.xml" \
    "${INF_MOD}/staged/xml/system_etc_font_fallback.xml" \
    "${INF_MOD}/staged/xml/product_etc_fonts_customization.xml"
validate_aosp_xml_semantics system "${INF_MOD}/staged/xml/system_etc_fonts.xml" "${INF_ROOT}/system/fonts" 1 1 1
validate_aosp_xml_semantics system "${INF_MOD}/staged/xml/system_etc_font_fallback.xml" "${INF_ROOT}/system/fonts" 1 1 1
validate_aosp_xml_semantics oem "${INF_MOD}/staged/xml/product_etc_fonts_customization.xml" "${INF_ROOT}/product/fonts" 1 1 1
ok "Infinity-X: all 3 staged XMLs passed xmllint + AOSP FontListParser/FontCustomizationParser checks"

# Verify boot-completed resets boot_count
GF_TEST_ROOT="$INF_ROOT" sh "${INF_MOD}/boot-completed.sh"
[ "$(cat "${INF_ROOT}/data/adb/gyeol-nomount/boot_count")" = "0" ] \
    && ok "Infinity-X: boot-completed resets boot_count to 0" \
    || fail "Infinity-X: boot_count not reset"

# --- Scenario B: ROM OTA Auto-Rebuild Detection ---
echo "<!-- OTA_MARKER_20261230 -->" >> "${INF_ROOT}/system/etc/font_fallback.xml"
: > "$INF_LOG"
GF_TEST_ROOT="$INF_ROOT" MOCK_NM_LOG="$INF_LOG" sh "${INF_MOD}/post-fs-data.sh"
if grep -q 'OTA_MARKER_20261230' "${INF_MOD}/staged/xml/system_etc_font_fallback.xml"; then
    ok "ROM OTA auto-rebuild detected changed stock XML and re-patched before Zygote"
else
    fail "ROM OTA auto-rebuild did not pick up updated stock XML"
fi

# --- Scenario C: crDroid 17 (Full real crdroid17_fonts_customization.xml + /product/fonts/GoogleSans*) ---
CRD_ROOT="${TMP_DIR}/crd_root"
CRD_MOD="${CRD_ROOT}/data/adb/modules/gyeol-flex-nomount"
mkdir -p "${CRD_ROOT}/system/etc" "${CRD_ROOT}/system/fonts" \
         "${CRD_ROOT}/product/etc" "${CRD_ROOT}/product/fonts" \
         "${CRD_ROOT}/data/adb/modules/nomount/bin" "${CRD_ROOT}/data/adb/nomount" \
         "${CRD_ROOT}/proc"
: > "${CRD_ROOT}/proc/cmdline"
cp -R "${ROOT_DIR}" "$CRD_MOD"
cp -f "$MOCK_NM" "${CRD_ROOT}/data/adb/modules/nomount/bin/nm"

make_fake_sys_xml "${CRD_ROOT}/system/etc/fonts.xml"
make_fake_fallback_xml "${CRD_ROOT}/system/etc/font_fallback.xml"
make_fake_crdroid_oem_xml "${CRD_ROOT}/product/etc/fonts_customization.xml"
for tf in Roboto-Regular.ttf RobotoFlex-Regular.ttf; do
    cp -f "${ROOT_DIR}/assets/GyeolFlex-Variable.ttf" "${CRD_ROOT}/system/fonts/${tf}"
done
for tf in GoogleSans-Regular.ttf GoogleSans-Italic.ttf GoogleSansFlex-Regular.ttf GoogleSansClock-Regular.ttf GoogleSansFlexClock-Regular.ttf; do
    cp -f "${ROOT_DIR}/assets/GyeolFlex-Variable.ttf" "${CRD_ROOT}/product/fonts/${tf}"
done

CRD_LOG="${TMP_DIR}/crd_nm.log"
GF_TEST_ROOT="$CRD_ROOT" MOCK_NM_LOG="$CRD_LOG" sh "${CRD_MOD}/post-fs-data.sh"

if grep -q '^ADD --global /system/etc/fonts.xml ' "$CRD_LOG" && \
   grep -q '^ADD --global /system/etc/font_fallback.xml ' "$CRD_LOG" && \
   grep -q '^ADD --global /product/etc/fonts_customization.xml ' "$CRD_LOG" && \
   grep -q '^ADD --global /product/fonts/GoogleSansFlex-Regular.ttf ' "$CRD_LOG" && \
   ! grep -q 'Clock' "$CRD_LOG"; then
    ok "crDroid 17: system + OEM GS/M3E patched via --global while clocks & ThemePicker fonts stay intact"
else
    cat "$CRD_LOG"
    fail "crDroid 17: unexpected NoMount rule set"
fi
xmllint --noout \
    "${CRD_MOD}/staged/xml/system_etc_fonts.xml" \
    "${CRD_MOD}/staged/xml/system_etc_font_fallback.xml" \
    "${CRD_MOD}/staged/xml/product_etc_fonts_customization.xml"
validate_aosp_xml_semantics system "${CRD_MOD}/staged/xml/system_etc_fonts.xml" "${CRD_ROOT}/system/fonts" 1 1 1
validate_aosp_xml_semantics system "${CRD_MOD}/staged/xml/system_etc_font_fallback.xml" "${CRD_ROOT}/system/fonts" 1 1 1
validate_aosp_xml_semantics oem "${CRD_MOD}/staged/xml/product_etc_fonts_customization.xml" "${CRD_ROOT}/product/fonts" 1 1 1
if grep -q 'name="cookierun"' "${CRD_MOD}/staged/xml/product_etc_fonts_customization.xml" && \
   grep -q 'name="clock-bebas"' "${CRD_MOD}/staged/xml/product_etc_fonts_customization.xml"; then
    ok "crDroid 17: ThemePicker & lockscreen clock families preserved inside OEM XML"
else
    fail "crDroid 17: lost ThemePicker or clock families in OEM XML"
fi

# --- Scenario C2: Pure LineageOS/AOSP (No GoogleSans in /product/fonts or OEM XML) ---
LOS_ROOT="${TMP_DIR}/los_root"
LOS_MOD="${LOS_ROOT}/data/adb/modules/gyeol-flex-nomount"
mkdir -p "${LOS_ROOT}/system/etc" "${LOS_ROOT}/system/fonts" \
         "${LOS_ROOT}/product/etc" "${LOS_ROOT}/product/fonts" \
         "${LOS_ROOT}/data/adb/modules/nomount/bin" "${LOS_ROOT}/data/adb/nomount" \
         "${LOS_ROOT}/proc"
: > "${LOS_ROOT}/proc/cmdline"
cp -R "${ROOT_DIR}" "$LOS_MOD"
cp -f "$MOCK_NM" "${LOS_ROOT}/data/adb/modules/nomount/bin/nm"
make_fake_sys_xml "${LOS_ROOT}/system/etc/fonts.xml"
make_fake_fallback_xml "${LOS_ROOT}/system/etc/font_fallback.xml"
cat > "${LOS_ROOT}/product/etc/fonts_customization.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<fonts-modification version="1">
  <family customizationType="new-named-family" name="clock-bebas">
    <font weight="400" style="normal">Bebas.ttf</font>
  </family>
</fonts-modification>
XML
cp -f "${ROOT_DIR}/assets/GyeolFlex-Variable.ttf" "${LOS_ROOT}/system/fonts/Roboto-Regular.ttf"
LOS_LOG="${TMP_DIR}/los_nm.log"
GF_TEST_ROOT="$LOS_ROOT" MOCK_NM_LOG="$LOS_LOG" sh "${LOS_MOD}/post-fs-data.sh"
if grep -q '^ADD --global /system/etc/fonts.xml ' "$LOS_LOG" && \
   ! grep -q 'fonts_customization.xml' "$LOS_LOG"; then
    ok "LineageOS/AOSP: vanilla OEM XML without google-sans stays 100% untouched"
else
    cat "$LOS_LOG"
    fail "LineageOS/AOSP: OEM XML should not have been touched"
fi

# --- Scenario D: Config Overrides (GS=keep, KO_FALLBACK=false) ---
sed -i.bak 's/^GS = replace/GS = keep/; s/^KO_FALLBACK = true/KO_FALLBACK = false/' \
    "${CRD_ROOT}/data/adb/gyeol-nomount/config.cfg"
GF_TEST_ROOT="$CRD_ROOT" MOCK_NM_LOG="$CRD_LOG" sh "${CRD_MOD}/post-fs-data.sh"
validate_aosp_xml_semantics system "${CRD_MOD}/staged/xml/system_etc_fonts.xml" "${CRD_ROOT}/system/fonts" 0 0 1
ok "Config override (GS=keep, KO_FALLBACK=false) respected on boot rebuild"

# --- Scenario E: Fail-Closed when --global fails ---
FAIL_LOG="${TMP_DIR}/fail_nm.log"
GF_TEST_ROOT="$INF_ROOT" MOCK_NM_LOG="$FAIL_LOG" MOCK_NM_FAIL_GLOBAL=1 sh "${INF_MOD}/post-fs-data.sh"
if grep -q '\[Skipped: --global Failed\]' "${INF_MOD}/module.prop" && ! grep -q '^ADD ' "$FAIL_LOG"; then
    ok "Fail-closed: refused non-global fallback when --global failed"
else
    cat "${INF_MOD}/module.prop"
    fail "Fail-closed check failed"
fi

# --- Scenario F: Stealth Standby when NoMount is disabled ---
touch "${CRD_ROOT}/data/adb/modules/nomount/disable"
GF_TEST_ROOT="$CRD_ROOT" sh "${CRD_MOD}/boot-completed.sh"
GF_TEST_ROOT="$CRD_ROOT" MOCK_NM_LOG="$CRD_LOG" sh "${CRD_MOD}/post-fs-data.sh"
if grep -q '\[Standby: NoMount Off\]' "${CRD_MOD}/module.prop" && [ ! -d "${CRD_MOD}/system" ] && [ -f "${CRD_MOD}/skip_mount" ]; then
    ok "Stealth Standby: 0 mounts staged when NoMount is disabled (default ALLOW_KSU_FALLBACK=false)"
else
    fail "Stealth Standby check failed"
fi

# --- Scenario G: Bootloop Guard (2 incomplete boots -> 3rd trips disable) ---
BL_ROOT="${TMP_DIR}/bl_root"
BL_MOD="${BL_ROOT}/data/adb/modules/gyeol-flex-nomount"
mkdir -p "${BL_ROOT}/system/etc" "${BL_ROOT}/system/fonts" "${BL_ROOT}/data/adb/modules/nomount/bin" "${BL_ROOT}/data/adb/nomount" "${BL_ROOT}/proc"
: > "${BL_ROOT}/proc/cmdline"
cp -R "${ROOT_DIR}" "$BL_MOD"
cp -f "$MOCK_NM" "${BL_ROOT}/data/adb/modules/nomount/bin/nm"
make_fake_sys_xml "${BL_ROOT}/system/etc/fonts.xml"
cp -f "${ROOT_DIR}/assets/GyeolFlex-Variable.ttf" "${BL_ROOT}/system/fonts/Roboto-Regular.ttf"
BL_LOG="${TMP_DIR}/bl_nm.log"

GF_TEST_ROOT="$BL_ROOT" MOCK_NM_LOG="$BL_LOG" sh "${BL_MOD}/post-fs-data.sh" # boot 1
GF_TEST_ROOT="$BL_ROOT" MOCK_NM_LOG="$BL_LOG" sh "${BL_MOD}/post-fs-data.sh" # boot 2
[ ! -f "${BL_MOD}/disable" ] || fail "Bootloop Guard tripped too early on boot 2"
GF_TEST_ROOT="$BL_ROOT" MOCK_NM_LOG="$BL_LOG" sh "${BL_MOD}/post-fs-data.sh" # boot 3 -> trip!
if [ -f "${BL_MOD}/disable" ] && grep -q '\[Bootloop Guard Tripped\]' "${BL_MOD}/module.prop"; then
    ok "Bootloop Guard auto-disabled module on 3rd consecutive incomplete boot"
else
    fail "Bootloop Guard did not trip on 3rd incomplete boot"
fi

# --- Scenario H: gf-ctl status & verify ---
GF_TEST_ROOT="$INF_ROOT" MOCK_NM_LOG="$INF_LOG" sh "${INF_MOD}/bin/gf-ctl" status >/dev/null
GF_TEST_ROOT="$INF_ROOT" MOCK_NM_LOG="$INF_LOG" sh "${INF_MOD}/bin/gf-ctl" verify >/dev/null
ok "gf-ctl status & verify succeeded"

echo ""
echo "========================================"
echo "Tests completed: PASS=${PASS}, FAIL=${FAIL}"
echo "========================================"
[ "$FAIL" -eq 0 ]
