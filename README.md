# Gyeol Flex (NoMount `--global`)

English | [한국어](README.ko.md)

Stealth KernelSU font module for **[Gyeol Flex](https://github.com/TheSeoo/gyeol-flex)** (5-axis Variable Font combining Google Sans Flex and Pretendard GOV: `wght`, `wdth`, `opsz`, `ROND`, `slnt`), built on the template lineage of [`nongthaihoang/custom_font_installer`](https://github.com/nongthaihoang/custom_font_installer) (`2025.10.1901 @ 1b9ba50`) and redesigned specifically for **NoMount `--global` VFS injection** on **Project Infinity-X** and **crDroid / LineageOS / AOSP** (Android 14-17).

## Key Architectural Differences from Stock CFI/OMF

| Area | Stock CFI / OMF | Gyeol Flex (NoMount `--global`) |
| --- | --- | --- |
| **Injection Engine** | Magic Mount / OverlayFS (`/system`, `/product`) | **`NoMount --global` VFS redirection** (`0` `/proc/self/mountinfo` entries, isolated `staged/` + `skip_mount`) |
| **UID Exclusion Safety** | Breaks or splits under UID-scoped NoMount | **`--global` (`NM_FLAG_GLOBAL`)** guarantees identical font & XML view for `zygote64`, normal apps, HMA-excluded apps, and `isolated` WebView/renderers |
| **Stealth Filename Strategy** | Creates new filenames (`ss.ttf`) or symlinks (`Roboto-Regular.ttf -> ...`) | **Reuses existing stock filenames** (`Roboto-Regular.ttf`, `RobotoFlex-Regular.ttf`, `GoogleSansFlex-Regular.ttf`) so NoMount activates `NM_NODE_NATIVE_FILE` (preserves stock `dev:ino` & zero readdir leaks) |
| **GMS / Play Integrity** | Runs `pm disable com.google.android.gms/...FontsProvider` | **Zero GMS tampering** — uses `postScriptName="GyeolFlex-Regular"` so Android's `updatableFontMap` naturally skips overriding our fonts |
| **Storage Footprint** | Creates `/sdcard/OhMyFont/config.cfg` (visible to all apps) | **Root-only `/data/adb/gyeol-nomount/` (`0700`)** — zero `/sdcard` trace |
| **ROM OTA Resilience** | Must re-flash ZIP after every ROM update | **Automatic pre-Zygote OTA detection** in `post-fs-data.sh` (auto-re-patches new stock XMLs on boot) |
| **Bootloop Protection** | Background `sleep 60` in `service.sh` | **Deterministic 2-boot Bootloop Guard** (auto-disables on 3rd incomplete boot; ignores offline charger boot) |

## Font Scope (Default)

- **Replaced with Gyeol Flex (5-axis VF):**
  - `sans-serif`, `sans-serif-condensed` (`wdth=75`), `roboto-flex`, `roboto`, `source-sans-pro`, OEM sans (`sys-sans-en`, `oplus-sans`) — full 100-900 upright + italic (`slnt=-10`)
  - `google-sans`, `google-sans-medium`, `google-sans-bold`, `google-sans-flex`, `google-sans-text*`
  - All 30 **Material 3 Expressive (M3E)** `variable-*` baseline + `variable-*-emphasized` (`ROND=100`, optical size `opsz` 11-57)
  - Korean fallback (`<family lang="ko">`) prepended ahead of stock `NotoSansCJK` while keeping `NotoSerifCJK` for `serif` and stock `NotoSansCJK` behind for rare CJK Extension glyphs
- **Preserved Stock:** Lockscreen clocks (`GoogleSansClock`, `GoogleSansFlexClock`, crDroid `clock-*`), `monospace`, `serif`, and `NotoColorEmoji`.

## Configuration & CLI (`gf-ctl`)

- Config file: `/data/adb/gyeol-nomount/config.cfg` (editable with root; preserves edits across module upgrades)
- Optional custom font override: place any valid TTF/OTF at `/data/adb/gyeol-nomount/font.ttf` (auto-picked up on next boot or `gf-ctl rebuild`)
- CLI commands (`su -c 'gf-ctl ...'`):
  - `gf-ctl status` — show active mode, font source, options, NoMount rule count, mount stealth check
  - `gf-ctl rules` — list staged manifest and live kernel `--global` rules
  - `gf-ctl rebuild` — re-patch staged XMLs immediately after editing `config.cfg` or replacing `font.ttf`
  - `gf-ctl verify` — SHA-256 verify live VFS paths against staged files
  - `gf-ctl reset-config` — restore default `config.cfg` (backs up previous config to `config.cfg.bak`)
  - `gf-ctl log` — inspect recent private module log

## Build & Test

```bash
./scripts/test.sh
./scripts/build.sh
# Optional: copy final ZIP to an archive directory
SYNC_DIR=/path/to/archive ./scripts/build.sh
```

---

## Copyright, License & Attribution

- **Module Scripts & Template Lineage:** Licensed under **GNU General Public License v3.0 (GPL-3.0)** ([LICENSE](LICENSE)), derived from [`nongthaihoang/custom_font_installer`](https://github.com/nongthaihoang/custom_font_installer) (`2025.10.1901 @ 1b9ba50`).
- **Bundled Font Software (`assets/GyeolFlex-Variable.ttf`):** Licensed under **SIL Open Font License, Version 1.1 (SIL OFL 1.1)** ([assets/LICENSE.txt](assets/LICENSE.txt)), built in [`TheSeoo/gyeol-flex`](https://github.com/TheSeoo/gyeol-flex).

### Upstream Attributions

| Component | Upstream Source | Copyright / Author | License | Notes |
| --- | --- | --- | --- | --- |
| **Module Template & Scripts** | [`nongthaihoang/custom_font_installer`](https://github.com/nongthaihoang/custom_font_installer) (`2025.10.1901 @ 1b9ba50`) | `nongthaihoang` (OMF / CFI) | **GNU GPL v3.0** | Redesigned for NoMount `--global` VFS injection |
| **Bundled Font (Latin / Flex Axes)** | [`googlefonts/googlesans-flex`](https://github.com/googlefonts/googlesans-flex) | `Copyright 2015 The Google Sans Flex Authors` | **SIL OFL 1.1** | No RFN declared |
| **Bundled Font (Hangul / CJK / Symbols)** | [`orioncactus/pretendard`](https://github.com/orioncactus/pretendard) (Pretendard GOV 1.3.9) | `Copyright (c) 2021, Kil Hyung-jin` | **SIL OFL 1.1** | Renamed to **Gyeol Flex** per RFN Section 3 |

### Disclaimer

- This project is an independent open-source derivative and is not affiliated with, endorsed by, or sponsored by Google LLC, Kil Hyung-jin (`orioncactus`), or `nongthaihoang`.
