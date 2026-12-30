#!/system/bin/sh
# Gyeol Flex (NoMount --global) — Shared Runtime Library (POSIX sh)
# Template lineage: nongthaihoang/custom_font_installer (2025.10.1901 @ 1b9ba50)
# Zero /dev/kmsg output, zero system.prop, zero resetprop, zero GMS pm disable, zero /sdcard footprint.

MOD_ID="gyeol-flex-nomount"
GF_ROOT="${GF_TEST_ROOT:-}"

STATE_DIR="${GF_ROOT}/data/adb/gyeol-nomount"
CONF_FILE="${STATE_DIR}/config.cfg"
OVERRIDE_FONT="${STATE_DIR}/font.ttf"
STOCK_XML_DIR="${STATE_DIR}/stock_xml"
SIG_FILE="${STATE_DIR}/last_signature"
RUNTIME_FILE="${STATE_DIR}/runtime.prop"
COUNT_FILE="${STATE_DIR}/boot_count"
LOG_FILE="${STATE_DIR}/module.log"

NOMOUNT_MOD="${GF_ROOT}/data/adb/modules/nomount"
NOMOUNT_DATA="${GF_ROOT}/data/adb/nomount"
KSU_BIN_DIR="${GF_ROOT}/data/adb/ksu/bin"

MAX_FAILED_BOOTS=2
BASE_DESC="Stealth M3E Gyeol Flex (5-axis VF) via NoMount --global (base: nongthaihoang/custom_font_installer #2025.10.1901@1b9ba50)."

ensure_state_dirs() {
    mkdir -p "$STATE_DIR" "$STOCK_XML_DIR" 2>/dev/null || true
    chmod 0700 "$STATE_DIR" "$STOCK_XML_DIR" 2>/dev/null || true
}

log_msg() {
    ensure_state_dirs
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'boot')" "$1" >> "$LOG_FILE" 2>/dev/null || true
    if [ -f "$LOG_FILE" ]; then
        _lines="$(wc -l < "$LOG_FILE" 2>/dev/null | tr -cd '0-9')"
        if [ -n "$_lines" ] && [ "$_lines" -gt 250 ] 2>/dev/null; then
            tail -n 150 "$LOG_FILE" > "${LOG_FILE}.tmp" 2>/dev/null && mv -f "${LOG_FILE}.tmp" "$LOG_FILE" 2>/dev/null || true
        fi
    fi
}

set_module_desc() {
    _prop="${1:?}"
    _status="${2:?}"
    [ -f "$_prop" ] || return 0
    awk -v d="${_status} ${BASE_DESC}" '
        /^description=/ { print "description=" d; next }
        { print }
    ' "$_prop" > "${_prop}.tmp" 2>/dev/null && mv -f "${_prop}.tmp" "$_prop" 2>/dev/null || true
    chmod 0644 "$_prop" 2>/dev/null || true
}

file_sha256() {
    [ -f "$1" ] || return 1
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" 2>/dev/null | awk '{print $1}'
    elif command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'
    else
        return 1
    fi
}

file_size_bytes() {
    [ -f "$1" ] || { printf '0'; return 1; }
    wc -c < "$1" 2>/dev/null | tr -cd '0-9'
}

is_charging_boot() {
    _cmd="$(cat "${GF_ROOT}/proc/cmdline" 2>/dev/null || true)"
    case " $_cmd " in
        *androidboot.mode=charger*|*androidboot.boot_reason=*charger*|*androidboot.bootreason=*charger*)
            return 0 ;;
    esac
    if command -v getprop >/dev/null 2>&1 && [ -z "$GF_ROOT" ]; then
        for _r in \
            "$(getprop ro.bootmode 2>/dev/null || true)" \
            "$(getprop ro.boot.mode 2>/dev/null || true)" \
            "$(getprop sys.boot.reason 2>/dev/null || true)"; do
            case "$_r" in
                *charger*) return 0 ;;
            esac
        done
    fi
    return 1
}

find_nm_bin() {
    if [ -n "${GF_TEST_NM_BIN:-}" ] && [ -x "$GF_TEST_NM_BIN" ]; then
        printf '%s' "$GF_TEST_NM_BIN"
        return 0
    fi
    if [ -x "${NOMOUNT_MOD}/bin/nm" ]; then
        printf '%s' "${NOMOUNT_MOD}/bin/nm"
        return 0
    fi
    if [ -x "${KSU_BIN_DIR}/nm" ]; then
        printf '%s' "${KSU_BIN_DIR}/nm"
        return 0
    fi
    if [ -z "$GF_ROOT" ] && command -v nm >/dev/null 2>&1; then
        _cand="$(command -v nm)"
        if "$_cand" version >/dev/null 2>&1; then
            printf '%s' "$_cand"
            return 0
        fi
    fi
    return 1
}

nomount_is_disabled() {
    [ ! -d "$NOMOUNT_MOD" ] || [ -f "${NOMOUNT_MOD}/disable" ] || [ -f "${NOMOUNT_MOD}/remove" ] || [ -f "${NOMOUNT_DATA}/disable" ]
}

resolve_part_dir() {
    # $1 = partition name (product | system_ext)
    if [ -d "${GF_ROOT}/${1}" ]; then
        printf '%s/%s' "$GF_ROOT" "$1"
    elif [ -d "${GF_ROOT}/system/${1}" ]; then
        printf '%s/system/%s' "$GF_ROOT" "$1"
    else
        printf '%s/%s' "$GF_ROOT" "$1"
    fi
}

to_vpath() {
    # Strip GF_ROOT prefix and normalize /system/product -> /product when top-level /product exists
    _raw="$1"
    if [ -n "$GF_ROOT" ]; then
        _raw="${_raw#"$GF_ROOT"}"
    fi
    case "$_raw" in
        /system/product/*)
            if [ -d "${GF_ROOT}/product" ]; then
                _raw="/product/${_raw#/system/product/}"
            fi
            ;;
        /system/system_ext/*)
            if [ -d "${GF_ROOT}/system_ext" ]; then
                _raw="/system_ext/${_raw#/system/system_ext/}"
            fi
            ;;
    esac
    printf '%s' "$_raw"
}

get_selinux_ctx() {
    # $1 = reference file or directory
    _ctx=""
    if [ -z "$GF_ROOT" ] && [ -e "$1" ]; then
        # shellcheck disable=SC2012
        _ctx="$(ls -Zd "$1" 2>/dev/null | awk '{print $1}')"
    fi
    case "$_ctx" in
        u:object_r:*) printf '%s' "$_ctx" ;;
        *) printf '%s' "u:object_r:system_file:s0" ;;
    esac
}

sync_file_metadata() {
    # $1 = staged file, $2 = reference stock file
    _staged="$1"
    _ref="$2"
    [ -f "$_staged" ] || return 1

    _owner="0:0"
    if [ -z "$GF_ROOT" ] && [ -e "$_ref" ] && command -v stat >/dev/null 2>&1; then
        _ro="$(stat -c '%u:%g' "$_ref" 2>/dev/null || true)"
        case "$_ro" in
            [0-9]*:[0-9]*) _owner="$_ro" ;;
        esac
    fi

    if [ -z "$GF_ROOT" ]; then
        chown "$_owner" "$_staged" 2>/dev/null || chown 0:0 "$_staged" 2>/dev/null || true
    fi
    chmod 0644 "$_staged" 2>/dev/null || true

    if [ -z "$GF_ROOT" ] && command -v chcon >/dev/null 2>&1; then
        _ctx="$(get_selinux_ctx "$_ref")"
        chcon "$_ctx" "$_staged" 2>/dev/null || true
    fi

    if [ -e "$_ref" ]; then
        touch -r "$_ref" "$_staged" 2>/dev/null || true
    fi
    return 0
}

# Validate TTF/OTF 4-byte magic header (00010000, OTTO, true)
is_valid_sfnt_font() {
    [ -f "$1" ] || return 1
    _sz="$(file_size_bytes "$1")"
    [ -n "$_sz" ] && [ "$_sz" -gt 16384 ] 2>/dev/null || return 1
    _magic="$(dd if="$1" bs=1 count=4 2>/dev/null | od -An -tx1 -v 2>/dev/null | tr -d ' \t\r\n')"
    case "$_magic" in
        00010000|4f54544f|74727565) return 0 ;;
        *) return 1 ;;
    esac
}

ensure_default_config() {
    # $1 = module root dir containing config.default.cfg
    _mroot="$1"
    ensure_state_dirs
    if [ ! -f "$CONF_FILE" ] && [ -f "${_mroot}/config.default.cfg" ]; then
        cp -f "${_mroot}/config.default.cfg" "$CONF_FILE"
        chmod 0600 "$CONF_FILE" 2>/dev/null || true
    fi
}

cfg_raw_val() {
    # $1 = key
    [ -f "$CONF_FILE" ] || return 0
    awk -v k="$1" '
        /^[ \t]*#/ { next }
        {
            line = $0
            sub(/\r$/, "", line)
            sub(/[ \t]*#.*$/, "", line)
            eq = index(line, "=")
            if (eq == 0) next
            lhs = substr(line, 1, eq - 1)
            rhs = substr(line, eq + 1)
            gsub(/^[ \t]+|[ \t]+$/, "", lhs)
            gsub(/^[ \t]+|[ \t]+$/, "", rhs)
            if (lhs == k) val = rhs
        }
        END { if (val != "") printf "%s", val }
    ' "$CONF_FILE"
}

sanitize_bool() {
    # $1 = raw, $2 = default
    case "$1" in
        true|TRUE|1|yes|on) printf 'true' ;;
        false|FALSE|0|no|off) printf 'false' ;;
        *) printf '%s' "$2" ;;
    esac
}

sanitize_num() {
    # $1 = raw (allows optional leading '-' and decimal, or CFI "wght 400" prefix), $2 = default
    _v="$1"
    case "$_v" in
        wght\ *|wdth\ *|opsz\ *|ROND\ *|slnt\ *)
            _v="$(printf '%s' "$_v" | awk '{print $2}')"
            ;;
    esac
    case "$_v" in
        ''|*[!0-9.-]*|--*|*.*.*)
            printf '%s' "$2"
            ;;
        -*)
            _rest="${_v#-}"
            case "$_rest" in
                ''|*-*|.*) printf '%s' "$2" ;;
                *) printf '%s' "$_v" ;;
            esac
            ;;
        .*)
            printf '%s' "$2"
            ;;
        *)
            printf '%s' "$_v"
            ;;
    esac
}

sanitize_psname() {
    # Allow PostScript-safe ASCII identifier [A-Za-z0-9._-]
    case "$1" in
        ''|*[!A-Za-z0-9._-]*) printf '%s' "$2" ;;
        *) printf '%s' "$1" ;;
    esac
}

load_config() {
    # $1 = module root dir
    ensure_default_config "$1"

    CFG_SANS="$(sanitize_bool "$(cfg_raw_val SANS)" "true")"
    _gs_raw="$(cfg_raw_val GS)"
    case "$_gs_raw" in
        replace|false|FALSE|0) CFG_GS="replace" ;;
        keep|true|TRUE|1)      CFG_GS="keep" ;;
        *)                     CFG_GS="replace" ;;
    esac
    CFG_KO_FALLBACK="$(sanitize_bool "$(cfg_raw_val KO_FALLBACK)" "true")"
    CFG_REPLACE_CLOCK="$(sanitize_bool "$(cfg_raw_val REPLACE_CLOCK)" "false")"
    CFG_ALLOW_KSU_FALLBACK="$(sanitize_bool "$(cfg_raw_val ALLOW_KSU_FALLBACK)" "false")"
    CFG_PSNAME="$(sanitize_psname "$(cfg_raw_val POSTSCRIPT_NAME)" "GyeolFlex-Regular")"

    CFG_UT="$(sanitize_num "$(cfg_raw_val UT)" "100")"
    CFG_UEL="$(sanitize_num "$(cfg_raw_val UEL)" "200")"
    CFG_UL="$(sanitize_num "$(cfg_raw_val UL)" "300")"
    CFG_UR="$(sanitize_num "$(cfg_raw_val UR)" "400")"
    CFG_UM="$(sanitize_num "$(cfg_raw_val UM)" "500")"
    CFG_USB="$(sanitize_num "$(cfg_raw_val USB)" "600")"
    CFG_UB="$(sanitize_num "$(cfg_raw_val UB)" "700")"
    CFG_UEB="$(sanitize_num "$(cfg_raw_val UEB)" "800")"
    CFG_UBL="$(sanitize_num "$(cfg_raw_val UBL)" "900")"

    CFG_UP_WDTH="$(sanitize_num "$(cfg_raw_val UPRIGHT_WDTH)" "100")"
    CFG_COND_WDTH="$(sanitize_num "$(cfg_raw_val CONDENSED_WDTH)" "75")"
    CFG_IT_SLNT="$(sanitize_num "$(cfg_raw_val ITALIC_SLNT)" "-10")"
    CFG_UP_ROND="$(sanitize_num "$(cfg_raw_val UPRIGHT_ROND)" "0")"
    CFG_EMPH_ROND="$(sanitize_num "$(cfg_raw_val EMPHASIZED_ROND)" "100")"
    CFG_DEF_OPSZ="$(sanitize_num "$(cfg_raw_val DEFAULT_OPSZ)" "18.0")"
    CFG_TXT_OPSZ="$(sanitize_num "$(cfg_raw_val TEXT_OPSZ)" "17.0")"
}

select_active_font_source() {
    # $1 = module root dir
    _mroot="$1"
    if [ -f "$OVERRIDE_FONT" ]; then
        if is_valid_sfnt_font "$OVERRIDE_FONT"; then
            ACTIVE_FONT_SRC="$OVERRIDE_FONT"
            ACTIVE_FONT_KIND="override"
            return 0
        fi
        log_msg "[warn] invalid override font at $OVERRIDE_FONT -> falling back to bundled GyeolFlex-Variable.ttf"
    fi
    _bundled="${_mroot}/assets/GyeolFlex-Variable.ttf"
    if is_valid_sfnt_font "$_bundled"; then
        ACTIVE_FONT_SRC="$_bundled"
        ACTIVE_FONT_KIND="bundled"
        return 0
    fi
    return 1
}

xml_key_for_vpath() {
    # Turn /system/etc/fonts.xml -> system_etc_fonts.xml
    printf '%s' "$1" | sed 's|^/||; s|/|_|g'
}

validate_patched_xml() {
    # $1 = xml file, $2 = mode (system | oem)
    _xf="$1"
    _xm="$2"
    [ -s "$_xf" ] || return 1
    if [ "$_xm" = "system" ]; then
        grep -q '<familyset' "$_xf" 2>/dev/null && grep -q '</familyset>' "$_xf" 2>/dev/null || return 1
    else
        grep -q '<fonts-modification' "$_xf" 2>/dev/null && grep -q '</fonts-modification>' "$_xf" 2>/dev/null || return 1
    fi
    # Ensure balanced <family>/<family-list>/<font> open and close tags
    awk '
        {
            s = $0
            while (match(s, /<\/?(family-list|family|font)([ \t\r\n>\/]|$)/)) {
                tok = substr(s, RSTART, RLENGTH)
                rest = substr(s, RSTART)
                gt = index(rest, ">")
                full = (gt > 0 ? substr(rest, 1, gt) : tok)
                sc = (full ~ /\/>$/)
                if (!sc) {
                    if (substr(tok, 1, 2) == "</") {
                        if (tok ~ /^<\/family-list/) fl--
                        else if (tok ~ /^<\/family/) fa--
                        else if (tok ~ /^<\/font/) fo--
                    } else {
                        if (tok ~ /^<family-list/) fl++
                        else if (tok ~ /^<family/) fa++
                        else if (tok ~ /^<font/) fo++
                    }
                }
                s = substr(s, RSTART + (gt > 0 ? gt : RLENGTH))
            }
        }
        END {
            if (fl != 0 || fa != 0 || fo != 0) exit 1
        }
    ' "$_xf"
}

enumerate_rom_xml_candidates() {
    _sys_dir="${GF_ROOT}/system/etc"
    _prd_dir="$(resolve_part_dir product)/etc"
    _ext_dir="$(resolve_part_dir system_ext)/etc"

    for _f in \
        "${_sys_dir}/fonts.xml" \
        "${_sys_dir}/font_fallback.xml" \
        "${_sys_dir}/fonts_base.xml" \
        "${_ext_dir}/fonts_base.xml"; do
        [ -f "$_f" ] && printf 'system\t%s\t%s\n' "$_f" "$(to_vpath "$_f")"
    done

    if [ -f "${_prd_dir}/fonts_customization.xml" ]; then
        printf 'oem\t%s\t%s\n' "${_prd_dir}/fonts_customization.xml" "$(to_vpath "${_prd_dir}/fonts_customization.xml")"
    fi
}

compute_environment_signature() {
    # $1 = module root dir, $2 = "live" (pre-injection stock paths) or "cached" (use stock_xml backups)
    _mroot="$1"
    _src_mode="${2:-live}"
    select_active_font_source "$_mroot" || return 1

    _conf_sha="$(file_sha256 "$CONF_FILE" 2>/dev/null || echo 'noconf')"
    _font_sz="$(file_size_bytes "$ACTIVE_FONT_SRC")"
    _awk_sha="$(file_sha256 "${_mroot}/lib/patch_font_xml.awk" 2>/dev/null || echo 'noawk')"

    _xml_part=""
    while IFS='	' read -r _mode _real _vpath; do
        [ -n "$_vpath" ] || continue
        _key="$(xml_key_for_vpath "$_vpath")"
        if [ "$_src_mode" = "cached" ] && [ -f "${STOCK_XML_DIR}/${_key}" ]; then
            _h="$(file_sha256 "${STOCK_XML_DIR}/${_key}" 2>/dev/null || echo 'err')"
        else
            _h="$(file_sha256 "$_real" 2>/dev/null || echo 'err')"
        fi
        _xml_part="${_xml_part}|${_vpath}:${_h}"
    done <<EOF
$(enumerate_rom_xml_candidates)
EOF

    _ttf_part=""
    _prd_fdir="$(resolve_part_dir product)/fonts"
    for _tf in \
        "${GF_ROOT}/system/fonts/Roboto-Regular.ttf" \
        "${GF_ROOT}/system/fonts/RobotoFlex-Regular.ttf" \
        "${GF_ROOT}/system/fonts/RobotoStatic-Regular.ttf" \
        "${GF_ROOT}/system/fonts/GoogleSansFlex-Regular.ttf" \
        "${GF_ROOT}/system/fonts/GoogleSans-Regular.ttf" \
        "${GF_ROOT}/system/fonts/GoogleSans-Italic.ttf" \
        "${_prd_fdir}/GoogleSansFlex-Regular.ttf" \
        "${_prd_fdir}/GoogleSans-Regular.ttf" \
        "${_prd_fdir}/GoogleSans-Italic.ttf" \
        "${_prd_fdir}/GoogleSansClock-Regular.ttf" \
        "${_prd_fdir}/GoogleSansFlexClock-Regular.ttf"; do
        if [ -f "$_tf" ] && [ ! -L "$_tf" ]; then
            _ttf_part="${_ttf_part}+$(to_vpath "$_tf")"
        fi
    done

    printf 'v1|awk=%s|cfg=%s|font=%s:%s|xml=%s|ttf=%s\n' \
        "$_awk_sha" "$_conf_sha" "$ACTIVE_FONT_KIND" "$_font_sz" "$_xml_part" "$_ttf_part"
}

snapshot_stock_xmls() {
    # $1 = "preboot" (before rules are injected; live paths ARE guaranteed stock)
    #   or "live"    (may already have NoMount --global rules active; avoid disturbing live rules)
    _phase="${1:-live}"
    ensure_state_dirs

    _nm=""
    if [ "$_phase" = "live" ] && ! nomount_is_disabled; then
        _nm="$(find_nm_bin || true)"
        if [ -n "$_nm" ] && [ -x "$_nm" ] && ! "$_nm" version >/dev/null 2>&1; then
            _nm=""
        fi
    fi

    while IFS='	' read -r _mode _real _vpath; do
        [ -n "$_vpath" ] || continue
        _key="$(xml_key_for_vpath "$_vpath")"
        _dst="${STOCK_XML_DIR}/${_key}"

        if [ "$_phase" = "live" ] && grep -q 'postScriptName="GyeolFlex' "$_real" 2>/dev/null; then
            # Current live path is already redirected by our active NoMount rule.
            if [ -s "$_dst" ]; then
                continue
            fi
            # No stock snapshot exists yet -> temporarily remove rule, snapshot stock, restore rule.
            if [ -n "$_nm" ]; then
                _old_target="$("$_nm" rule list --mod="$MOD_ID" 2>/dev/null | awk -v vp="$_vpath" '$1==vp && $2=="->" {print $3; exit}')"
                "$_nm" rule del "$_vpath" >/dev/null 2>&1 || true
                if ! grep -q 'postScriptName="GyeolFlex' "$_real" 2>/dev/null; then
                    cp -f "$_real" "${_dst}.tmp" 2>/dev/null && mv -f "${_dst}.tmp" "$_dst" 2>/dev/null || true
                    chmod 0600 "$_dst" 2>/dev/null || true
                fi
                if [ -n "$_old_target" ] && [ -f "$_old_target" ]; then
                    "$_nm" rule add --global "$_vpath" "$_old_target" >/dev/null 2>&1 || true
                fi
            fi
            continue
        fi

        cp -f "$_real" "${_dst}.tmp" 2>/dev/null && \
            mv -f "${_dst}.tmp" "$_dst" 2>/dev/null || true
        chmod 0600 "$_dst" 2>/dev/null || true
    done <<EOF
$(enumerate_rom_xml_candidates)
EOF

    return 0
}

rebuild_staged_files() {
    # $1 = target module dir ($MODPATH during install, $MODDIR at boot/CLI)
    # $2 = phase ("preboot" | "install" | "live")
    _mroot="${1:?}"
    _phase="${2:-live}"
    _awk="${_mroot}/lib/patch_font_xml.awk"
    _stage="${_mroot}/staged"
    _stage_tmp="${_mroot}/staged.tmp.$$"

    [ -f "$_awk" ] || { log_msg "[error] missing $_awk"; return 2; }

    load_config "$_mroot"
    select_active_font_source "$_mroot" || { log_msg "[error] no valid SFNT font source"; return 3; }

    if [ "$_phase" = "preboot" ]; then
        snapshot_stock_xmls "preboot"
    else
        snapshot_stock_xmls "live"
    fi

    rm -rf "$_stage_tmp" 2>/dev/null || true
    mkdir -p "${_stage_tmp}/xml" || return 4

    # 1. Detect existing stock regular font files (NEVER symlinks, NEVER non-existent names!)
    _sys_fdir="${GF_ROOT}/system/fonts"
    _prd_fdir="$(resolve_part_dir product)/fonts"

    SYS_PRIMARY_NAME=""
    for _cand in Roboto-Regular.ttf RobotoStatic-Regular.ttf; do
        if [ -f "${_sys_fdir}/${_cand}" ] && [ ! -L "${_sys_fdir}/${_cand}" ]; then
            SYS_PRIMARY_NAME="$_cand"
            break
        fi
    done
    if [ -z "$SYS_PRIMARY_NAME" ]; then
        rm -rf "$_stage_tmp" 2>/dev/null || true
        log_msg "[error] stock Roboto-Regular.ttf not found in $_sys_fdir"
        return 5
    fi

    SYS_FLEX_NAME="$SYS_PRIMARY_NAME"
    if [ -f "${_sys_fdir}/RobotoFlex-Regular.ttf" ] && [ ! -L "${_sys_fdir}/RobotoFlex-Regular.ttf" ]; then
        SYS_FLEX_NAME="RobotoFlex-Regular.ttf"
    fi

    PRD_PRIMARY_NAME=""
    if [ "$CFG_GS" = "replace" ]; then
        for _cand in GoogleSansFlex-Regular.ttf GoogleSans-Regular.ttf; do
            if [ -f "${_prd_fdir}/${_cand}" ] && [ ! -L "${_prd_fdir}/${_cand}" ]; then
                PRD_PRIMARY_NAME="$_cand"
                break
            fi
        done
    fi

    PRD_CLOCK_NAME=""
    if [ "$CFG_REPLACE_CLOCK" = "true" ]; then
        for _cand in GoogleSansFlexClock-Regular.ttf GoogleSansClock-Regular.ttf; do
            if [ -f "${_prd_fdir}/${_cand}" ] && [ ! -L "${_prd_fdir}/${_cand}" ]; then
                PRD_CLOCK_NAME="$_cand"
                break
            fi
        done
    fi

    # 2. Stage single physical font file (and distinct product copy ONLY if SELinux contexts differ)
    _staged_sys_font="${_stage_tmp}/font_sys.ttf"
    cp -f "$ACTIVE_FONT_SRC" "$_staged_sys_font" || { rm -rf "$_stage_tmp"; return 6; }
    sync_file_metadata "$_staged_sys_font" "${_sys_fdir}/${SYS_PRIMARY_NAME}"

    _sys_ctx="$(get_selinux_ctx "${_sys_fdir}/${SYS_PRIMARY_NAME}")"
    _staged_prd_font="$_staged_sys_font"
    _prd_font_rel="font_sys.ttf"
    if [ -n "$PRD_PRIMARY_NAME" ] || [ -n "$PRD_CLOCK_NAME" ]; then
        _ref_prd="${_prd_fdir}/${PRD_PRIMARY_NAME:-$PRD_CLOCK_NAME}"
        _prd_ctx="$(get_selinux_ctx "$_ref_prd")"
        if [ "$_prd_ctx" != "$_sys_ctx" ]; then
            _staged_prd_font="${_stage_tmp}/font_prd.ttf"
            _prd_font_rel="font_prd.ttf"
            cp -f "$ACTIVE_FONT_SRC" "$_staged_prd_font" || { rm -rf "$_stage_tmp"; return 6; }
            sync_file_metadata "$_staged_prd_font" "$_ref_prd"
        fi
    fi

    _rules_manifest="${_stage_tmp}/rules.tsv"
    : > "$_rules_manifest"

    add_manifest_font_rule() {
        # $1 = real stock path, $2 = relative staged path under staged/
        if [ -f "$1" ] && [ ! -L "$1" ]; then
            printf 'font\t%s\t%s\t%s\n' "$(to_vpath "$1")" "$2" "$1" >> "$_rules_manifest"
        fi
    }

    if [ "$CFG_SANS" = "true" ] || [ "$CFG_GS" = "replace" ] || [ "$CFG_KO_FALLBACK" = "true" ]; then
        add_manifest_font_rule "${_sys_fdir}/${SYS_PRIMARY_NAME}" "font_sys.ttf"
    fi
    if [ "$CFG_SANS" = "true" ]; then
        [ "$SYS_FLEX_NAME" != "$SYS_PRIMARY_NAME" ] && add_manifest_font_rule "${_sys_fdir}/${SYS_FLEX_NAME}" "font_sys.ttf"
        [ "$SYS_PRIMARY_NAME" != "RobotoStatic-Regular.ttf" ] && add_manifest_font_rule "${_sys_fdir}/RobotoStatic-Regular.ttf" "font_sys.ttf"
    fi
    if [ "$CFG_GS" = "replace" ]; then
        for _gf in GoogleSansFlex-Regular.ttf GoogleSans-Regular.ttf GoogleSans-Italic.ttf; do
            add_manifest_font_rule "${_sys_fdir}/${_gf}" "font_sys.ttf"
            add_manifest_font_rule "${_prd_fdir}/${_gf}" "$_prd_font_rel"
        done
    fi
    if [ "$CFG_REPLACE_CLOCK" = "true" ]; then
        for _cf in GoogleSansClock-Regular.ttf GoogleSansFlexClock-Regular.ttf; do
            add_manifest_font_rule "${_sys_fdir}/${_cf}" "font_sys.ttf"
            add_manifest_font_rule "${_prd_fdir}/${_cf}" "$_prd_font_rel"
        done
    fi

    # 3. Patch & validate all ROM font XMLs
    _xml_count=0
    while IFS='	' read -r _mode _real _vpath; do
        [ -n "$_vpath" ] || continue
        _key="$(xml_key_for_vpath "$_vpath")"
        _src_xml="${STOCK_XML_DIR}/${_key}"
        [ -f "$_src_xml" ] || _src_xml="$_real"
        _out_xml="${_stage_tmp}/xml/${_key}"

        if [ "$_mode" = "system" ]; then
            awk -f "$_awk" \
                -v mode="system" \
                -v font_file="$SYS_PRIMARY_NAME" \
                -v flex_file="$SYS_FLEX_NAME" \
                -v clock_file="$SYS_PRIMARY_NAME" \
                -v ps_name="$CFG_PSNAME" \
                -v sans="$CFG_SANS" \
                -v gs="$CFG_GS" \
                -v ko_fallback="$CFG_KO_FALLBACK" \
                -v replace_clock="$CFG_REPLACE_CLOCK" \
                -v w1="$CFG_UT" -v w2="$CFG_UEL" -v w3="$CFG_UL" \
                -v w4="$CFG_UR" -v w5="$CFG_UM" -v w6="$CFG_USB" \
                -v w7="$CFG_UB" -v w8="$CFG_UEB" -v w9="$CFG_UBL" \
                -v up_wdth="$CFG_UP_WDTH" \
                -v cond_wdth="$CFG_COND_WDTH" \
                -v it_slnt="$CFG_IT_SLNT" \
                -v up_rond="$CFG_UP_ROND" \
                -v emph_rond="$CFG_EMPH_ROND" \
                -v def_opsz="$CFG_DEF_OPSZ" \
                -v txt_opsz="$CFG_TXT_OPSZ" \
                "$_src_xml" > "$_out_xml"
            _awk_rc=$?
        else
            # OEM (/product/etc/fonts_customization.xml):
            # If no GoogleSans*.ttf exists in /product/fonts and stock OEM XML has no google-sans/variable-* blocks
            # (e.g. vanilla crDroid 17 ThemePicker + clock XML), leave it 100% untouched!
            if [ -z "$PRD_PRIMARY_NAME" ] && [ "$CFG_REPLACE_CLOCK" != "true" ] && \
               ! grep -qE 'name="(google-sans|variable-)' "$_src_xml" 2>/dev/null; then
                rm -f "$_out_xml" 2>/dev/null || true
                continue
            fi

            awk -f "$_awk" \
                -v mode="oem" \
                -v font_file="$PRD_PRIMARY_NAME" \
                -v flex_file="$PRD_PRIMARY_NAME" \
                -v clock_file="${PRD_CLOCK_NAME:-$PRD_PRIMARY_NAME}" \
                -v ps_name="$CFG_PSNAME" \
                -v sans="$CFG_SANS" \
                -v gs="$CFG_GS" \
                -v ko_fallback="$CFG_KO_FALLBACK" \
                -v replace_clock="$CFG_REPLACE_CLOCK" \
                -v w1="$CFG_UT" -v w2="$CFG_UEL" -v w3="$CFG_UL" \
                -v w4="$CFG_UR" -v w5="$CFG_UM" -v w6="$CFG_USB" \
                -v w7="$CFG_UB" -v w8="$CFG_UEB" -v w9="$CFG_UBL" \
                -v up_wdth="$CFG_UP_WDTH" \
                -v cond_wdth="$CFG_COND_WDTH" \
                -v it_slnt="$CFG_IT_SLNT" \
                -v up_rond="$CFG_UP_ROND" \
                -v emph_rond="$CFG_EMPH_ROND" \
                -v def_opsz="$CFG_DEF_OPSZ" \
                -v txt_opsz="$CFG_TXT_OPSZ" \
                "$_src_xml" > "$_out_xml"
            _awk_rc=$?
        fi

        if [ "$_awk_rc" -ne 0 ] || ! validate_patched_xml "$_out_xml" "$_mode"; then
            rm -rf "$_stage_tmp" 2>/dev/null || true
            log_msg "[error] XML patch/validation failed for $_vpath (mode=$_mode, rc=$_awk_rc)"
            return 7
        fi

        sync_file_metadata "$_out_xml" "$_real"
        printf 'xml\t%s\t%s\t%s\n' "$_vpath" "xml/${_key}" "$_real" >> "$_rules_manifest"
        _xml_count=$((_xml_count + 1))
    done <<EOF
$(enumerate_rom_xml_candidates)
EOF

    if [ "$_xml_count" -eq 0 ]; then
        rm -rf "$_stage_tmp" 2>/dev/null || true
        log_msg "[error] zero XML files staged"
        return 8
    fi

    # 4. Atomic swap into $MODDIR/staged
    chmod 0755 "$_stage_tmp" "${_stage_tmp}/xml" 2>/dev/null || true
    rm -rf "${_stage}.old" 2>/dev/null || true
    [ -d "$_stage" ] && mv -f "$_stage" "${_stage}.old" 2>/dev/null || true
    if ! mv -f "$_stage_tmp" "$_stage" 2>/dev/null; then
        [ -d "${_stage}.old" ] && mv -f "${_stage}.old" "$_stage" 2>/dev/null || true
        rm -rf "$_stage_tmp" 2>/dev/null || true
        return 9
    fi
    rm -rf "${_stage}.old" 2>/dev/null || true

    compute_environment_signature "$_mroot" "cached" > "$SIG_FILE" 2>/dev/null || true
    chmod 0600 "$SIG_FILE" 2>/dev/null || true

    # Manage KSU fallback partition dirs vs strict NoMount zero-partition isolation
    if nomount_is_disabled && [ "$CFG_ALLOW_KSU_FALLBACK" = "true" ]; then
        stage_ksu_fallback_partitions "$_mroot"
    else
        rm -rf "${_mroot}/system" "${_mroot}/product" "${_mroot}/system_ext" 2>/dev/null || true
        : > "${_mroot}/skip_mount"
    fi

    log_msg "[rebuild] staged ${ACTIVE_FONT_KIND} font (sys=${SYS_PRIMARY_NAME}, prd=${PRD_PRIMARY_NAME:-none}, xmls=${_xml_count})"
    return 0
}

stage_ksu_fallback_partitions() {
    _mroot="${1:?}"
    _manifest="${_mroot}/staged/rules.tsv"
    [ -f "$_manifest" ] || return 1
    rm -rf "${_mroot}/system" "${_mroot}/product" "${_mroot}/system_ext" "${_mroot}/skip_mount" 2>/dev/null || true
    while IFS='	' read -r _kind _vpath _rel _ref; do
        [ -n "$_vpath" ] || continue
        _dst="${_mroot}${_vpath}"
        mkdir -p "${_dst%/*}" 2>/dev/null || true
        cp -af "${_mroot}/staged/${_rel}" "$_dst" 2>/dev/null || return 1
    done < "$_manifest"
    return 0
}

apply_nomount_global_rules() {
    # $1 = module root dir ($MODDIR), $2 = nm binary path
    _mroot="${1:?}"
    _nm="${2:?}"
    _manifest="${_mroot}/staged/rules.tsv"
    [ -f "$_manifest" ] || return 2

    # Ensure partition folders are absent so nomount/metamount.sh NEVER overwrites --global rules!
    rm -rf "${_mroot}/system" "${_mroot}/product" "${_mroot}/system_ext" 2>/dev/null || true
    : > "${_mroot}/skip_mount"

    _font_rules=0
    _xml_rules=0
    _first_xml_vpath=""
    _first_xml_staged=""

    while IFS='	' read -r _kind _vpath _rel _ref; do
        [ -n "$_vpath" ] || continue
        _staged_path="${_mroot}/staged/${_rel}"
        if [ ! -f "$_staged_path" ]; then
            log_msg "[error] missing staged file $_staged_path"
            rollback_nomount_rules "$_mroot" "$_nm"
            return 3
        fi
        sync_file_metadata "$_staged_path" "${GF_ROOT}${_vpath}"

        _out="$("$_nm" rule add --global "$_vpath" "$_staged_path" 2>&1)"
        _rc=$?
        if [ "$_rc" -ne 0 ]; then
            log_msg "[error] nm rule add --global failed for $_vpath (rc=$_rc, out=$_out)"
            rollback_nomount_rules "$_mroot" "$_nm"
            return 4
        fi

        if [ "$_kind" = "font" ]; then
            _font_rules=$((_font_rules + 1))
        else
            _xml_rules=$((_xml_rules + 1))
            if [ -z "$_first_xml_vpath" ]; then
                _first_xml_vpath="$_vpath"
                _first_xml_staged="$_staged_path"
            fi
        fi
    done < "$_manifest"

    # VFS post-check on real device (when GF_ROOT is empty)
    if [ -z "$GF_ROOT" ] && [ -n "$_first_xml_vpath" ] && [ -f "$_first_xml_vpath" ]; then
        _want_sha="$(file_sha256 "$_first_xml_staged" || true)"
        _got_sha="$(file_sha256 "$_first_xml_vpath" || true)"
        if [ -n "$_want_sha" ] && [ -n "$_got_sha" ] && [ "$_want_sha" != "$_got_sha" ]; then
            log_msg "[error] VFS post-check SHA mismatch on $_first_xml_vpath (got=$_got_sha want=$_want_sha)"
            rollback_nomount_rules "$_mroot" "$_nm"
            return 5
        fi
    fi

    cat > "${RUNTIME_FILE}.tmp" <<EOF
INJECT_MODE=nomount-global
FONT_RULES=${_font_rules}
XML_RULES=${_xml_rules}
FONT_SOURCE=${ACTIVE_FONT_KIND:-bundled}
UPDATED_AT=$(date '+%Y-%m-%dT%H:%M:%S' 2>/dev/null || echo 'boot')
EOF
    mv -f "${RUNTIME_FILE}.tmp" "$RUNTIME_FILE" 2>/dev/null || true
    chmod 0600 "$RUNTIME_FILE" 2>/dev/null || true
    return 0
}

rollback_nomount_rules() {
    _mroot="${1:?}"
    _nm="${2:?}"
    _manifest="${_mroot}/staged/rules.tsv"
    [ -f "$_manifest" ] || return 0
    while IFS='	' read -r _kind _vpath _rel _ref; do
        [ -n "$_vpath" ] || continue
        "$_nm" rule del "$_vpath" >/dev/null 2>&1 || true
    done < "$_manifest"
}
