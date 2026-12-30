# Gyeol Flex (NoMount) — O(N) POSIX awk Font XML Patcher
# Compatible with macOS BSD awk, Android toybox awk, and KernelSU busybox awk.
# Modes (-v mode=...):
#   system : /system/etc/fonts.xml, /system/etc/font_fallback.xml, fonts_base.xml (<familyset>)
#   oem    : /product/etc/fonts_customization.xml (<fonts-modification>)
# Zero OMF watermarks, preserves comments/indentation of untouched families, handles <family-list>.

BEGIN {
    if (mode == "") mode = "system"
    if (ps_name == "") ps_name = "GyeolFlex-Regular"
    if (sans == "") sans = "true"
    if (gs == "") gs = "replace"
    if (ko_fallback == "") ko_fallback = "true"
    if (replace_clock == "") replace_clock = "false"

    w_val[1] = (w1 != "" ? w1 : "100")
    w_val[2] = (w2 != "" ? w2 : "200")
    w_val[3] = (w3 != "" ? w3 : "300")
    w_val[4] = (w4 != "" ? w4 : "400")
    w_val[5] = (w5 != "" ? w5 : "500")
    w_val[6] = (w6 != "" ? w6 : "600")
    w_val[7] = (w7 != "" ? w7 : "700")
    w_val[8] = (w8 != "" ? w8 : "800")
    w_val[9] = (w9 != "" ? w9 : "900")

    if (up_wdth == "") up_wdth = "100"
    if (cond_wdth == "") cond_wdth = "75"
    if (it_slnt == "") it_slnt = "-10"
    if (up_rond == "") up_rond = "0"
    if (emph_rond == "") emph_rond = "100"
    if (def_opsz == "") def_opsz = "18.0"
    if (txt_opsz == "") txt_opsz = "17.0"
    if (flex_file == "") flex_file = font_file

    tok_state = "TEXT"
    rem = ""

    in_block = ""
    block_buf = ""
    block_name = ""
    block_lang = ""
    in_serif_font = 0
    serif_ko_buf = ""

    emitted_gs = 0
    prepended_ko = 0
    pending_ws = ""
}

function get_tag_name(tag,    s, m) {
    if (substr(tag, 1, 4) == "<!--") return "!comment"
    if (substr(tag, 1, 2) == "<?") return "?xml"
    if (substr(tag, 1, 2) == "<!") return "!decl"
    s = substr(tag, 2, length(tag) - 2)
    sub(/^[ \t\r\n]+/, "", s)
    if (match(s, /^\/?[A-Za-z0-9_.:-]+/)) {
        m = substr(s, RSTART, RLENGTH)
        return m
    }
    return ""
}

function is_self_closing(tag) {
    return (tag ~ /\/>$/)
}

function get_attr(tag, attr,    pat, seg, q) {
    pat = "[ \t\r\n]" attr "[ \t\r\n]*=[ \t\r\n]*\"[^\"]*\""
    if (match(tag, pat)) {
        seg = substr(tag, RSTART, RLENGTH)
        q = index(seg, "\"")
        seg = substr(seg, q + 1)
        return substr(seg, 1, length(seg) - 1)
    }
    pat = "[ \t\r\n]" attr "[ \t\r\n]*=[ \t\r\n]*'[^']*'"
    if (match(tag, pat)) {
        seg = substr(tag, RSTART, RLENGTH)
        q = index(seg, "'")
        seg = substr(seg, q + 1)
        return substr(seg, 1, length(seg) - 1)
    }
    return ""
}

function is_clock_family(name) {
    return (name == "google-sans-clock" || name == "google-sans-flex-clock" || name ~ /^clock-/)
}

function is_gs_or_m3e_family(name) {
    if (name == "") return 0
    if (is_clock_family(name)) return 0
    if (name == "google-sans" || name == "google-sans-medium" || name == "google-sans-bold") return 1
    if (name == "google-sans-flex" || name == "google-sans-flex-medium" || name == "google-sans-flex-bold") return 1
    if (name == "google-sans-text" || name == "google-sans-text-medium" || name == "google-sans-text-bold") return 1
    if (name == "google-sans-text-italic" || name == "google-sans-text-medium-italic" || name == "google-sans-text-bold-italic") return 1
    if (name ~ /^variable-(display|headline|title|label|body)-(large|medium|small)(-emphasized)?$/) return 1
    return 0
}

function is_sans_replace_family(name) {
    if (name == "sans-serif" || name == "sans-serif-condensed") return 1
    if (name == "roboto-flex" || name == "roboto" || name == "source-sans-pro") return 1
    if (name == "sys-sans-en" || name == "oplus-sans" || name == "oneplus-sans" || name == "sans-serif-flex") return 1
    return 0
}

function lang_has_ko(lang,    n, arr, i, item) {
    if (lang == "") return 0
    n = split(lang, arr, ",")
    for (i = 1; i <= n; i++) {
        item = arr[i]
        gsub(/^[ \t]+|[ \t]+$/, "", item)
        if (item == "ko" || item == "ko-KR" || item == "und-Kore" || item == "und-Hang") return 1
    }
    return 0
}

function emit_font_entry(indent, ffile, weight_num, style_str, wght_axis, wdth_axis, slnt_axis, opsz_axis, rond_axis) {
    printf "%s<font weight=\"%s\" style=\"%s\" postScriptName=\"%s\">%s\n", indent, weight_num, style_str, ps_name, ffile
    if (wght_axis != "") printf "%s  <axis tag=\"wght\" stylevalue=\"%s\" />\n", indent, wght_axis
    if (wdth_axis != "") printf "%s  <axis tag=\"wdth\" stylevalue=\"%s\" />\n", indent, wdth_axis
    if (opsz_axis != "") printf "%s  <axis tag=\"opsz\" stylevalue=\"%s\" />\n", indent, opsz_axis
    if (rond_axis != "" && rond_axis != "0" && rond_axis != "0.0") {
        printf "%s  <axis tag=\"ROND\" stylevalue=\"%s\" />\n", indent, rond_axis
    }
    if (slnt_axis != "") printf "%s  <axis tag=\"slnt\" stylevalue=\"%s\" />\n", indent, slnt_axis
    printf "%s</font>\n", indent
}

function emit_full_9weight_family(fam_name, ffile, wdth_axis, is_oem,    hdr, i, wn) {
    if (is_oem) {
        hdr = sprintf("  <family customizationType=\"new-named-family\" name=\"%s\">", fam_name)
    } else {
        hdr = sprintf("    <family name=\"%s\">", fam_name)
    }
    printf "%s\n", hdr
    for (i = 1; i <= 9; i++) {
        wn = i * 100
        emit_font_entry(is_oem ? "    " : "      ", ffile, wn, "normal", w_val[i], wdth_axis, "0", "", up_rond)
    }
    for (i = 1; i <= 9; i++) {
        wn = i * 100
        emit_font_entry(is_oem ? "    " : "      ", ffile, wn, "italic", w_val[i], wdth_axis, it_slnt, "", up_rond)
    }
    printf "%s\n", (is_oem ? "  </family>" : "    </family>")
}

function emit_m3e_single_family(fam_name, ffile, weight_idx, opsz_val, rond_val, is_oem,    ind, wn) {
    ind = (is_oem ? "  " : "    ")
    wn = weight_idx * 100
    if (is_oem) {
        printf "%s<family customizationType=\"new-named-family\" name=\"%s\">\n", ind, fam_name
    } else {
        printf "%s<family name=\"%s\">\n", ind, fam_name
    }
    emit_font_entry(ind "  ", ffile, wn, "normal", w_val[weight_idx], up_wdth, "", opsz_val, rond_val)
    printf "%s</family>\n", ind
}

function emit_gs_and_m3e_suite(ffile, is_oem,    ind, f_ind, i, idx) {
    if (ffile == "") return
    ind = (is_oem ? "  " : "    ")
    f_ind = ind "  "

    # 1. google-sans (400..700 normal + italic)
    if (is_oem) printf "%s<family customizationType=\"new-named-family\" name=\"google-sans\">\n", ind
    else printf "%s<family name=\"google-sans\">\n", ind
    for (idx = 4; idx <= 7; idx++) {
        emit_font_entry(f_ind, ffile, idx * 100, "normal", w_val[idx], up_wdth, "0", def_opsz, up_rond)
    }
    for (idx = 4; idx <= 7; idx++) {
        emit_font_entry(f_ind, ffile, idx * 100, "italic", w_val[idx], up_wdth, it_slnt, def_opsz, up_rond)
    }
    printf "%s</family>\n", ind

    # 2. google-sans-medium & google-sans-bold
    if (is_oem) printf "%s<family customizationType=\"new-named-family\" name=\"google-sans-medium\">\n", ind
    else printf "%s<family name=\"google-sans-medium\">\n", ind
    emit_font_entry(f_ind, ffile, 500, "normal", w_val[5], up_wdth, "0", def_opsz, up_rond)
    emit_font_entry(f_ind, ffile, 700, "normal", w_val[7], up_wdth, "0", def_opsz, up_rond)
    printf "%s</family>\n", ind

    if (is_oem) printf "%s<family customizationType=\"new-named-family\" name=\"google-sans-bold\">\n", ind
    else printf "%s<family name=\"google-sans-bold\">\n", ind
    emit_font_entry(f_ind, ffile, 700, "normal", w_val[7], up_wdth, "0", def_opsz, up_rond)
    printf "%s</family>\n", ind

    # 3. google-sans-flex (100..900 normal + italic) + aliases
    emit_full_9weight_family("google-sans-flex", ffile, up_wdth, is_oem)
    printf "%s<alias name=\"google-sans-flex-medium\" to=\"google-sans-flex\" weight=\"500\" />\n", ind

    # 4. google-sans-text + aliases + italic variants
    if (is_oem) printf "%s<family customizationType=\"new-named-family\" name=\"google-sans-text\">\n", ind
    else printf "%s<family name=\"google-sans-text\">\n", ind
    for (idx = 4; idx <= 7; idx++) {
        emit_font_entry(f_ind, ffile, idx * 100, "normal", w_val[idx], up_wdth, "0", txt_opsz, up_rond)
    }
    for (idx = 4; idx <= 7; idx++) {
        emit_font_entry(f_ind, ffile, idx * 100, "italic", w_val[idx], up_wdth, it_slnt, txt_opsz, up_rond)
    }
    printf "%s</family>\n", ind

    printf "%s<alias name=\"google-sans-text-medium\" to=\"google-sans-text\" weight=\"500\" />\n", ind
    printf "%s<alias name=\"google-sans-text-bold\" to=\"google-sans-text\" weight=\"700\" />\n", ind

    if (is_oem) printf "%s<family customizationType=\"new-named-family\" name=\"google-sans-text-italic\">\n", ind
    else printf "%s<family name=\"google-sans-text-italic\">\n", ind
    emit_font_entry(f_ind, ffile, 400, "italic", w_val[4], up_wdth, it_slnt, txt_opsz, up_rond)
    printf "%s</family>\n", ind

    if (is_oem) printf "%s<family customizationType=\"new-named-family\" name=\"google-sans-text-medium-italic\">\n", ind
    else printf "%s<family name=\"google-sans-text-medium-italic\">\n", ind
    emit_font_entry(f_ind, ffile, 500, "italic", w_val[5], up_wdth, it_slnt, txt_opsz, up_rond)
    printf "%s</family>\n", ind

    if (is_oem) printf "%s<family customizationType=\"new-named-family\" name=\"google-sans-text-bold-italic\">\n", ind
    else printf "%s<family name=\"google-sans-text-bold-italic\">\n", ind
    emit_font_entry(f_ind, ffile, 700, "italic", w_val[7], up_wdth, it_slnt, txt_opsz, up_rond)
    printf "%s</family>\n", ind

    # 5. Material 3 Expressive (M3E) baseline variable-* (15 families)
    emit_m3e_single_family("variable-display-large",   ffile, 4, "57.0", up_rond, is_oem)
    emit_m3e_single_family("variable-display-medium",  ffile, 4, "45.0", up_rond, is_oem)
    emit_m3e_single_family("variable-display-small",   ffile, 4, "36.0", up_rond, is_oem)
    emit_m3e_single_family("variable-headline-large",  ffile, 4, "32.0", up_rond, is_oem)
    emit_m3e_single_family("variable-headline-medium", ffile, 4, "28.0", up_rond, is_oem)
    emit_m3e_single_family("variable-headline-small",  ffile, 4, "24.0", up_rond, is_oem)
    emit_m3e_single_family("variable-title-large",     ffile, 4, "22.0", up_rond, is_oem)
    emit_m3e_single_family("variable-title-medium",    ffile, 5, "16.0", up_rond, is_oem)
    emit_m3e_single_family("variable-title-small",     ffile, 5, "14.0", up_rond, is_oem)
    emit_m3e_single_family("variable-label-large",     ffile, 5, "14.0", up_rond, is_oem)
    emit_m3e_single_family("variable-label-medium",    ffile, 5, "12.0", up_rond, is_oem)
    emit_m3e_single_family("variable-label-small",     ffile, 5, "11.0", up_rond, is_oem)
    emit_m3e_single_family("variable-body-large",      ffile, 4, "16.0", up_rond, is_oem)
    emit_m3e_single_family("variable-body-medium",     ffile, 4, "14.0", up_rond, is_oem)
    emit_m3e_single_family("variable-body-small",      ffile, 4, "12.0", up_rond, is_oem)

    # 6. Material 3 Expressive (M3E) emphasized variable-*-emphasized (15 families, ROND=emph_rond)
    emit_m3e_single_family("variable-display-large-emphasized",   ffile, 5, "57.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-display-medium-emphasized",  ffile, 5, "45.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-display-small-emphasized",   ffile, 5, "36.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-headline-large-emphasized",  ffile, 5, "32.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-headline-medium-emphasized", ffile, 5, "28.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-headline-small-emphasized",  ffile, 5, "24.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-title-large-emphasized",     ffile, 5, "22.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-title-medium-emphasized",    ffile, 6, "16.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-title-small-emphasized",     ffile, 6, "14.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-label-large-emphasized",     ffile, 6, "14.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-label-medium-emphasized",    ffile, 6, "12.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-label-small-emphasized",     ffile, 6, "11.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-body-large-emphasized",      ffile, 5, "16.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-body-medium-emphasized",     ffile, 5, "14.0", emph_rond, is_oem)
    emit_m3e_single_family("variable-body-small-emphasized",      ffile, 5, "12.0", emph_rond, is_oem)
}

function emit_ko_fallback_family(ffile, serif_snippet,    i, wn) {
    printf "    <family lang=\"ko\">\n"
    for (i = 1; i <= 9; i++) {
        wn = i * 100
        emit_font_entry("      ", ffile, wn, "normal", w_val[i], up_wdth, "0", "", up_rond)
    }
    for (i = 1; i <= 9; i++) {
        wn = i * 100
        emit_font_entry("      ", ffile, wn, "italic", w_val[i], up_wdth, it_slnt, "", up_rond)
    }
    if (serif_snippet != "") {
        printf "      %s\n", serif_snippet
    }
    printf "    </family>\n"
}

function finish_captured_block(    use_file) {
    if (mode == "system") {
        # Before the very first unnamed/fallback <family>, emit GS + M3E suite so named families precede fallbacks
        if (block_name == "" && gs == "replace" && !emitted_gs && font_file != "") {
            emit_gs_and_m3e_suite(font_file, 0)
            emitted_gs = 1
            printf "\n"
        }

        if (sans == "true" && is_sans_replace_family(block_name) && font_file != "") {
            if (block_name == "sans-serif-condensed") {
                emit_full_9weight_family(block_name, font_file, cond_wdth, 0)
            } else if (block_name == "roboto-flex") {
                use_file = (flex_file != "" ? flex_file : font_file)
                emit_full_9weight_family(block_name, use_file, up_wdth, 0)
            } else {
                emit_full_9weight_family(block_name, font_file, up_wdth, 0)
            }
            return
        }

        if (gs == "replace" && is_gs_or_m3e_family(block_name)) {
            # Stripped here; canonical GS + M3E suite is emitted once cleanly
            return
        }

        if (replace_clock == "true" && is_clock_family(block_name) && font_file != "") {
            emit_full_9weight_family(block_name, font_file, up_wdth, 0)
            return
        }

        if (ko_fallback == "true" && block_name == "" && lang_has_ko(block_lang) && !prepended_ko && font_file != "") {
            emit_ko_fallback_family(font_file, serif_ko_buf)
            prepended_ko = 1
            printf "%s%s", pending_ws, block_buf
            return
        }

        printf "%s%s", pending_ws, block_buf
    } else if (mode == "oem") {
        if (gs == "replace" && is_gs_or_m3e_family(block_name)) {
            # Stripped; re-emitted before </fonts-modification> if font_file (PRD_FONT_FILE) is available
            return
        }

        if (replace_clock == "true" && (block_name == "google-sans-clock" || block_name == "google-sans-flex-clock")) {
            use_file = (clock_file != "" ? clock_file : font_file)
            if (use_file != "") {
                printf "  <family customizationType=\"new-named-family\" name=\"%s\">\n", block_name
                printf "    <font postScriptName=\"%s\">%s</font>\n", ps_name, use_file
                printf "  </family>\n"
                return
            }
        }

        printf "%s%s", pending_ws, block_buf
    }
}

function flush_pending_ws() {
    if (pending_ws != "") {
        printf "%s", pending_ws
        pending_ws = ""
    }
}

function handle_token(kind, val,    tname, sc, aname, fb_attr) {
    if (in_block != "") {
        block_buf = block_buf val
        if (in_block == "family" && kind == "TAG") {
            tname = get_tag_name(val)
            sc = is_self_closing(val)
            if (tname == "font") {
                fb_attr = get_attr(val, "fallbackFor")
                if (fb_attr == "serif") {
                    if (serif_ko_buf != "") serif_ko_buf = serif_ko_buf "\n      "
                    serif_ko_buf = serif_ko_buf val
                    if (!sc) in_serif_font = 1
                }
            } else if (tname == "/font" && in_serif_font) {
                serif_ko_buf = serif_ko_buf val
                in_serif_font = 0
            } else if (in_serif_font) {
                serif_ko_buf = serif_ko_buf val
            }

            if (tname == "/family") {
                finish_captured_block()
                pending_ws = ""
                in_block = ""
                block_buf = ""
                block_name = ""
                block_lang = ""
                in_serif_font = 0
                serif_ko_buf = ""
            }
        } else if (in_block == "family" && in_serif_font) {
            serif_ko_buf = serif_ko_buf val
        } else if (in_block == "family-list" && kind == "TAG") {
            tname = get_tag_name(val)
            if (tname == "/family-list") {
                finish_captured_block()
                pending_ws = ""
                in_block = ""
                block_buf = ""
                block_name = ""
                block_lang = ""
            }
        } else if (in_block == "alias" && kind == "TAG") {
            tname = get_tag_name(val)
            if (tname == "/alias") {
                pending_ws = ""
                in_block = ""
                block_buf = ""
            }
        }
        return
    }

    if (kind == "TEXT") {
        if (val ~ /^[ \t\n]*$/) {
            pending_ws = pending_ws val
        } else {
            flush_pending_ws()
            printf "%s", val
        }
        return
    }

    if (kind != "TAG") {
        flush_pending_ws()
        printf "%s", val
        return
    }

    tname = get_tag_name(val)
    sc = is_self_closing(val)

    if (tname == "family-list") {
        block_name = get_attr(val, "name")
        block_lang = get_attr(val, "lang")
        block_buf = val
        if (sc) {
            finish_captured_block()
            pending_ws = ""
            block_buf = ""
            block_name = ""
            block_lang = ""
        } else {
            in_block = "family-list"
        }
        return
    }

    if (tname == "family") {
        block_name = get_attr(val, "name")
        block_lang = get_attr(val, "lang")
        block_buf = val
        in_serif_font = 0
        serif_ko_buf = ""
        if (sc) {
            finish_captured_block()
            pending_ws = ""
            block_buf = ""
            block_name = ""
            block_lang = ""
        } else {
            in_block = "family"
        }
        return
    }

    if (tname == "alias") {
        aname = get_attr(val, "name")
        if (gs == "replace" && is_gs_or_m3e_family(aname)) {
            if (!sc) in_block = "alias"
            else pending_ws = ""
            return
        }
        flush_pending_ws()
        printf "%s", val
        return
    }

    if (mode == "system" && tname == "/familyset") {
        if (gs == "replace" && !emitted_gs && font_file != "") {
            emit_gs_and_m3e_suite(font_file, 0)
            emitted_gs = 1
        }
        if (ko_fallback == "true" && !prepended_ko && font_file != "") {
            emit_ko_fallback_family(font_file, "")
            prepended_ko = 1
        }
        pending_ws = ""
        printf "%s\n", val
        return
    }

    if (mode == "oem" && tname == "/fonts-modification") {
        if (gs == "replace" && font_file != "") {
            emit_gs_and_m3e_suite(font_file, 1)
        }
        pending_ws = ""
        printf "%s\n", val
        return
    }

    flush_pending_ws()
    printf "%s", val
}

{
    sub(/\r$/, "", $0)
    rem = rem $0 "\n"
    while (rem != "") {
        if (tok_state == "COMMENT") {
            p = index(rem, "-->")
            if (p == 0) {
                handle_token("COMMENT", rem)
                rem = ""
                break
            }
            handle_token("COMMENT", substr(rem, 1, p + 2))
            rem = substr(rem, p + 3)
            tok_state = "TEXT"
        } else if (tok_state == "TAG") {
            p = index(rem, ">")
            if (p == 0) {
                break
            }
            handle_token("TAG", substr(rem, 1, p))
            rem = substr(rem, p + 1)
            tok_state = "TEXT"
        } else {
            p = index(rem, "<")
            if (p == 0) {
                handle_token("TEXT", rem)
                rem = ""
                break
            }
            if (p > 1) {
                handle_token("TEXT", substr(rem, 1, p - 1))
                rem = substr(rem, p)
            }
            if (substr(rem, 1, 4) == "<!--") {
                tok_state = "COMMENT"
            } else if (length(rem) < 4 && (rem == "<" || rem == "<!" || rem == "<!-")) {
                break
            } else {
                tok_state = "TAG"
            }
        }
    }
}

END {
    if (rem != "") {
        handle_token("TEXT", rem)
    }
    flush_pending_ws()
}
