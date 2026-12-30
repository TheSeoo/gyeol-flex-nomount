# Gyeol Flex (NoMount `--global`)

[English](README.md) | 한국어

**[Gyeol Flex](https://github.com/TheSeoo/gyeol-flex)**(Google Sans Flex + Pretendard GOV 5축 가변 폰트: `wght`, `wdth`, `opsz`, `ROND`, `slnt`)용 스텔스 KernelSU 폰트 모듈입니다. [`nongthaihoang/custom_font_installer`](https://github.com/nongthaihoang/custom_font_installer) (`2025.10.1901 @ 1b9ba50`) 템플릿 계보를 기반으로, **Project Infinity-X** 및 **crDroid / LineageOS / AOSP** (Android 14-17)의 **NoMount `--global` VFS 주입** 환경에 맞춰 재설계했습니다.

## 순정 CFI/OMF와의 주요 구조적 차이

| 항목 | 순정 CFI / OMF | Gyeol Flex (NoMount `--global`) |
| --- | --- | --- |
| **주입 엔진** | Magic Mount / OverlayFS (`/system`, `/product`) | **`NoMount --global` VFS 리다이렉션** (`/proc/self/mountinfo` 항목 `0`개, 격리된 `staged/` + `skip_mount`) |
| **UID 제외 안전성** | UID 범위 NoMount에서 깨지거나 분리됨 | **`--global` (`NM_FLAG_GLOBAL`)**으로 `zygote64`, 일반 앱, HMA 제외 앱, `isolated` WebView/렌더러에 동일한 폰트 및 XML 뷰 보장 |
| **스텔스 파일명 전략** | 새 파일명(`ss.ttf`) 또는 심볼릭 링크(`Roboto-Regular.ttf -> ...`) 생성 | **기존 순정 파일명 재사용** (`Roboto-Regular.ttf`, `RobotoFlex-Regular.ttf`, `GoogleSansFlex-Regular.ttf`)으로 NoMount `NM_NODE_NATIVE_FILE` 활성화 (순정 `dev:ino` 유지 및 readdir 노출 0) |
| **GMS / Play Integrity** | `pm disable com.google.android.gms/...FontsProvider` 실행 | **GMS 무수정** — `postScriptName="GyeolFlex-Regular"` 사용으로 Android `updatableFontMap`이 커스텀 폰트를 덮어쓰지 않도록 처리 |
| **저장소 흔적** | 모든 앱에서 보이는 `/sdcard/OhMyFont/config.cfg` 생성 | **루트 전용 `/data/adb/gyeol-nomount/` (`0700`)** — `/sdcard` 흔적 없음 |
| **ROM OTA 대응** | ROM 업데이트마다 ZIP 재플래싱 필요 | `post-fs-data.sh`에서 **Zygote 이전 자동 OTA 감지** (부팅 시 새 순정 XML 자동 재패치) |
| **부트루프 보호** | `service.sh` 내 백그라운드 `sleep 60` | **결정적 2회 부팅 부트루프 가드** (3번째 미완료 부팅 시 자동 비활성화, 오프라인 충전 부팅 제외) |

## 폰트 적용 범위 (기본값)

- **Gyeol Flex (5축 가변 폰트)로 교체:**
  - `sans-serif`, `sans-serif-condensed` (`wdth=75`), `roboto-flex`, `roboto`, `source-sans-pro`, OEM sans (`sys-sans-en`, `oplus-sans`) — 100-900 전체 정체 + 이탤릭(`slnt=-10`)
  - `google-sans`, `google-sans-medium`, `google-sans-bold`, `google-sans-flex`, `google-sans-text*`
  - **Material 3 Expressive (M3E)** `variable-*` 기본 및 `variable-*-emphasized` (`ROND=100`, `opsz` 11-57) 전체 30종
  - 한국어 폴백(`<family lang="ko">`)을 순정 `NotoSansCJK` 앞에 우선 배치하면서 `serif`용 `NotoSerifCJK`와 희귀 한자 확장 글리프용 순정 `NotoSansCJK`는 뒤쪽에 유지
- **순정 유지:** 잠금화면 시계(`GoogleSansClock`, `GoogleSansFlexClock`, crDroid `clock-*`), `monospace`, `serif`, `NotoColorEmoji`.

## 설정 및 CLI (`gf-ctl`)

- 설정 파일: `/data/adb/gyeol-nomount/config.cfg` (루트 권한으로 편집 가능, 모듈 업그레이드 시 설정 유지)
- 선택적 커스텀 폰트 덮어쓰기: 유효한 TTF/OTF 파일을 `/data/adb/gyeol-nomount/font.ttf`에 배치하면 다음 부팅 또는 `gf-ctl rebuild` 시 자동 반영
- CLI 명령어 (`su -c 'gf-ctl ...'`):
  - `gf-ctl status` — 활성 모드, 폰트 소스, 옵션, NoMount 규칙 수, 마운트 스텔스 상태 확인
  - `gf-ctl rules` — 스테이징 매니페스트 및 실시간 커널 `--global` 규칙 목록 출력
  - `gf-ctl rebuild` — `config.cfg` 수정 또는 `font.ttf` 교체 후 스테이징 XML 즉시 재패치
  - `gf-ctl verify` — 실시간 VFS 경로와 스테이징 파일 간 SHA-256 검증
  - `gf-ctl reset-config` — 기본 `config.cfg` 복원 (기존 설정은 `config.cfg.bak`로 백업)
  - `gf-ctl log` — 최근 비공개 모듈 로그 확인

## 빌드 및 테스트

```bash
./scripts/test.sh
./scripts/build.sh
# 선택: 최종 ZIP을 아카이브 폴더로 복사
SYNC_DIR=/path/to/archive ./scripts/build.sh
```

---

## 저작권, 라이선스 및 출처 안내

- **모듈 스크립트 및 템플릿 계보:** [`nongthaihoang/custom_font_installer`](https://github.com/nongthaihoang/custom_font_installer) (`2025.10.1901 @ 1b9ba50`) 기반의 **GNU General Public License v3.0 (GPL-3.0)** ([LICENSE](LICENSE)) 라이선스입니다.
- **번들 폰트 소프트웨어 (`assets/GyeolFlex-Variable.ttf`):** [`TheSeoo/gyeol-flex`](https://github.com/TheSeoo/gyeol-flex)에서 빌드된 **SIL Open Font License, Version 1.1 (SIL OFL 1.1)** ([assets/LICENSE.txt](assets/LICENSE.txt)) 라이선스입니다.

### 원본 출처

| 구성 요소 | 원본 출처 | 저작권 / 제작자 | 라이선스 | 비고 |
| --- | --- | --- | --- | --- |
| **모듈 템플릿 및 스크립트** | [`nongthaihoang/custom_font_installer`](https://github.com/nongthaihoang/custom_font_installer) (`2025.10.1901 @ 1b9ba50`) | `nongthaihoang` (OMF / CFI) | **GNU GPL v3.0** | NoMount `--global` VFS 주입용으로 재설계 |
| **번들 폰트 (로마자 / Flex 축)** | [`googlefonts/googlesans-flex`](https://github.com/googlefonts/googlesans-flex) | `Copyright 2015 The Google Sans Flex Authors` | **SIL OFL 1.1** | 예약 폰트명 없음 |
| **번들 폰트 (한글 / 한자 / 기호)** | [`orioncactus/pretendard`](https://github.com/orioncactus/pretendard) (Pretendard GOV 1.3.9) | `Copyright (c) 2021, Kil Hyung-jin` | **SIL OFL 1.1** | RFN 제3조 준수를 위해 **Gyeol Flex**로 개명 |

### 면책 고지

- 본 프로젝트는 독립적인 오픈소스 파생 프로젝트이며 Google LLC, Kil Hyung-jin(`orioncactus`), `nongthaihoang`과 어떠한 제휴·후원·공식 보증 관계도 없습니다.
