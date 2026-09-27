# Galaxy Book3 Go 5G (SC7280) Ubuntu 26.04 ARM64 포팅 — 재현 안내서 (PORTING-GUIDE)

> **r111–r116 작업 기록(현재 상태, 라운드별 요약, 열린 항목, 이어서 하는 방법): [WORK-LOG-r111-r116.md](WORK-LOG-r111-r116.md).** §1.1·§2.1·§2.2 는 2026-09-29 에 r116·compose 기준으로 고쳤다.

작성 2026-09-27. 대상 독자: 이 프로젝트를 처음 보는 에이전트.
이 문서는 **실제로 동작이 확인된 절차만** 담는다. 실패한 시도는 "하지 말 것"(§11)과 교훈으로만 남긴다.
정본 기록은 여전히 `README.md`(라운드별 §3.x), `installed-overlay/CHANGES.md`(설치본 변경 §1–§88, 이하 **CH §n**),
`docs/INSTALLED-TO-IMAGE.md`(설치본 → 이미지 표, 이하 **I2I**), `R111-PLAN.md`, `notes/lessons-installed-phase.md`(이하 **LES**)다.
이 문서와 그 파일들이 어긋나면 **그 파일들이 이긴다.** 줄 번호·md5 는 2026-09-27 기준이다.

용어: **라이브(LIVE)** = USB 스틱의 설치 매체 트리(`/root/rootfs26`), **설치 트리(INST)** = 설치될 시스템 트리(`/root/install-rootfs26`),
**설치본** = 내장 UFS 에 설치되어 돌고 있는 노트북, **메인** = 조율 에이전트, **작업 에이전트** = 서브에이전트.

---

## 1. 목표와 최종 상태

### 1.1 목표
Samsung Galaxy Book3 Go 5G (NT345XPA, Qualcomm SC7280 / Snapdragon 7c+ Gen 3, 보드 "Hermes2", Windows-on-ARM 기기)에
Ubuntu 26.04 (resolute) ARM64 를 올린다. 산출물은 **라이브 USB 이미지 한 개**
(`book3go-port\ubuntu-galaxybook3go-live-mbr.img`, 라운드는 md5 로만 구별; **현재 r116, 3,859,808,256 bytes, md5 9c5db9382fc1466aee3d724bcb1748cc**)이고,
사용자가 Rufus 로 USB 에 쓰고, 라이브에서 설치한다. 부팅 메뉴는 두 개: **0 = 그래픽 데스크톱 설치기(ubuntu-desktop-bootstrap, 기본)**, 1 = 글자 설치기(subiquity TUI). 두 설치기 모두 같은 autoinstall 을 읽는다(README §3.142). 전체 현황: docs/WORK-LOG-r111-r116.md.

### 1.2 작업의 두 시기
| 시기 | 기간 | 방식 |
|---|---|---|
| 이미지 반복 | r1 – r110 (README §3.1–§3.123) | 매 라운드 이미지 빌드 → 스틱 부팅 → collect.sh 로그 → 분석가 3명×부팅 + 감독 3명 |
| 설치본 반복 | 2026-09-26 – (README §3.124–§3.135) | r110 설치본에서 SSH 로 실시간 수정·시험 → `installed-overlay/` 기록 → 다음 이미지(r111)에 한 번에 반영 |

두 번째 방식이 훨씬 빠르다(사용자: "이미지 매번 만드는것보다 이게 훨씬 편하네"). 새 에이전트는 **설치본 반복**으로 시작한다(§6).

### 1.3 r111 에 들어가는 기능 (R111-PLAN 머리 "r111 current list", I2I §2.1)
| 영역 | 상태 | 근거 |
|---|---|---|
| 부팅 | GRUB 기본 `book3go-chgled` (병합 DTB), 예비 `book3go-chgled-nodp`, `book3go-typec`, `book3go-full`, `book3go-modem` | autoinstall.yaml, grub-42_book3go |
| 패널·GPU | eDP (BOE 0x0868, 패치 0005), freedreno GL 4.6, Vulkan(turnip), GPU 315–550 MHz | README §3.95, I-GFX |
| 외장 모니터 | 오른쪽 USB-C DP alt mode → 도크 HDMI, 패널과 동시 출력, 144 Hz 18 bpp(HBR2×2), 부팅 때 꽂혀 있어도 인식 | I-TYPEC, I-HDMI, CH §62–65 |
| USB-C | 양쪽 포트 충전, 도크 재연결, USB3 5000M, 도크 유선랜 | I-TYPEC, I-USBC-R (s2mm006 v2.6) |
| 소리 | 좌우 스피커, 내장 마이크 1개(DMIC4/5), HDMI 소리(재생 중 뽑기/꽂기 안전), BT 이어폰 자동 전환 | I24b, I-HDMIAUD, I-BTSW |
| 충전 LED | 충전 중 빨강, 완충 초록, 배터리 꺼짐 | I-LED v2 |
| 전원 | 덮개 닫으면 s2idle(외장 모니터 연결 시 무시), 전원 버튼·RTC 깨우기, 절전 전후 EFS 해시 확인 훅 | I-PWR, CH §73 |
| 영상 | venus 하드웨어 H.264 디코드(iris 끔), mpv + yt-dlp 경로 | I23, I-GFX |
| 입력 | 내장 키보드(태블릿 태그 제거), Fn 키 전부(hid-book3go-kbd: Fn+F9 화면, Fn Lock), 한/영 키(ibus-hangul), 터치패드 스크롤 0.4 | I9–I13, I-KBD, I-SCROLL |
| 모뎀 | MPSS 부팅, LTE/5G NR(n77/78) 대역 인식, EFS 읽기 전용 보호(데이터 통신은 사용자 결정으로 범위 밖) | I21, CH §40 |
| 무선 | Wi-Fi(WCN6750/ath11k), Bluetooth(bdaddr 주입) | README §3.79–3.86 |
| 데스크톱 | Ubuntu GNOME(gdm3/Wayland), Ptyxis, Chrome 기본, 한국어 화면 + 영어 폴더, 로그인 화면 100% | I-GNOME, I-GREETER, I-LOCALE |
| 메모리 | zram(= RAM 크기, zstd), swappiness 180 | I-GFX |
| 업데이트 내성 | dpkg-divert, updates/ 모듈, hold, 외부 커널 핀 -1, postupdate-check | I-UPD, CH §82 |

미해결(범위 밖): 3마이크 배열(WCD938x SoundWire 캡처, I-MIC3), 외부(아날로그) 마이크, 삼성 EC 기능(충전 상한·그립 센서, I-SEC),
모뎀 데이터, 대기 전력 측정, 부팅 GPU 오류(8번 중 1번), 지문(장치 없음). §12 참고.

> **r111 빌드 상태 (이 문서 작성 시점, 확인한 사실만):** `evidence/r111/STATUS.txt` 의 마지막 줄은
> `2026-09-27T10:19:31Z running: image` (image 단계 재개). 호스트의 이미지 파일은 아직 r110 것(2026-09-26 17:26)이다.
> README 에 r111 이미지 절(md5 + 네 소제목)이 아직 없다. **r111 이미지가 완성됐다고 가정하지 말고 STATUS/build.log 부터 읽어라.**

---

## 2. 환경

### 2.1 Windows 호스트
- Windows 11 + Docker Desktop(WSL2 백엔드). 모든 빌드는 Docker 컨테이너 **`kernelbuild`** 안에서 한다(`docker exec kernelbuild bash -lc "..."`).
- 호스트 저장소: `%USERPROFILE%/Documents\vscode-workspace\book3go-port\` (git 저장소 아님, `.gitignore` 없음).
- **2026-09-28 이전 뒤(README §3.141):** 컨테이너는 저장소 최상위 `docker-compose.yml` 로 띄운다(`docker compose up -d` / `docker compose down`). **`/root/port` 는 이제 이 저장소의 compose bind mount**(`.:/data/repo` → `/root/port`)라서 `docker cp` 동기화가 필요 없다. 리눅스 트리와 `/root` 는 호스트 `C:\book3go-data\images\*.ext4`(sparse ext4 이미지, 엔트리포인트가 loop 로 붙임)에 있고 vhdx 에는 없다. 아래의 `docker cp` 이야기는 이전 이전 기록이다.
- (이전 이전) 컨테이너의 `/root/port` 는 호스트 폴더의 bind mount 가 아니었다. 호스트에서 고친 파일은 `docker cp` 로 넣고, 빌드 직전에 양쪽 md5 를 대조했다.
  r111 step7 의 첫 실패가 이 동기화 누락이었다(R111-PLAN Addendum 9).
- 모든 파일은 **LF**. `READ-ME-FIRST.txt` 만 의도적으로 CRLF.
- **commit 메모리 함정 (notes/host-ops.md, LES §7):** Docker Desktop 이 API 500 / WSL bootstrap `0xc00000fd` 로 계속 죽으면
  원인은 **Windows commit 고갈**이다(30.6 GB 중 0.4 GB 남음, AppXSvc 를 담은 svchost 가 14 GB private).
  - `Restart-Service AppXSvc` 는 관리자여도 실패, `taskkill /F /PID` 도 결국 거부됐다.
  - **통한 해결: Windows 재부팅**(여유 commit 1.9 → 21 GB). 한도 ≈ RAM 16 GB + 페이지 파일 ~14 GB.
  - "남은 RAM"과 "남은 commit"은 **다른 양**이다. 빌드 전에 commit 여유를 재라.
  - r110 에선 image 단계에서 commit ~98% 까지 올라갔고, 컨테이너 안 `drop_caches` 로 버텼다(README §3.123).
- 호스트 도구: `compact-docker-vhdx.ps1`(WSL 디스크 압축), PowerShell 5.1(`&&` 없음).

### 2.2 kernelbuild 컨테이너 배치
| 경로 | 내용 |
|---|---|
| `/root/kernel` | 커널 git 트리, `7.3.0-rc3-dirty` (HANDOFF-CODEX §1). 우리 DTS/overlay 는 untracked 로 복사됨 |
| `/root/rootfs26` | 라이브(스틱) 트리 = `$LIVE` |
| `/root/install-rootfs26` | 설치 트리 = `$INST` (squashfs 로 스틱에 실리고 curtin 이 풀어 설치) |
| `/root/pkgplan` | 오프라인 패키지 계획(mkplan.py → plan → fetch.sh), debs.md5, 참조 DTB |
| `/root/port` | 호스트 `book3go-port` 의 **compose bind mount**(2026-09-28 부터; 전에는 docker cp 사본). 빌드 스크립트가 `$PORT=/root/port` 로 읽음 |
| (데이터 위치) | `/root`=home.ext4, `/root/kernel`=kernel.ext4, `/root/install-rootfs26`, `/root/rootfs26` 은 호스트 `C:\book3go-data\images\` 의 ext4 이미지. 같은 .ext4 를 두 컨테이너에 동시에 붙이지 않는다 |
| `/root/iso` | 스틱 ISO 스테이징(casper/, boot/) |
| `/root/local-repo` | 설치용 평면 apt 저장소 원본 (`/opt/local-repo`, 라이브는 `/var/lib/local-repo`) |
| `${ICECC_VERSION}` | icecc 크로스 툴체인 환경 |
| `/root/r111-extmod/`, `/root/hdmiboot/msm-0016.ko` | r111 외부 모듈 산출물, 0016 msm.ko |
| `/root/private-capture-20260927` | 포맷 전 비공개 백업(EFS 등). **읽기 전용, 공개 금지** |
| `/root/ubuntu-galaxybook3go-live-mbr.img` | 빌드된 이미지(컨테이너 쪽) |

`fix_rootfs.sh` 는 **반드시 두 인자**로 부른다: `fix_rootfs.sh /root/rootfs26 /root/install-rootfs26`.
인자 없이 부르면 조용히 옛 24.04 트리(`/root/rootfs`)로 간다(HANDOFF-CODEX §1). 다른 스크립트도 `LIVE=/root/rootfs26 INST=/root/install-rootfs26` 을 export 한다.

### 2.3 icecc 분산 커널 빌드 (항상, 처음부터)
- 사용자 지시(2026-09-27): "커널빌드 너무 오래걸리면 리눅스pc랑 나눠서 작업해 … 혼자하지마". 로컬 `make -j4` 는 65분에 11.5k 중 1.9k 객체, icecc 는 약 7배.
- 우분투 PC `<ICECC_SCHEDULER>`(SSH 사용자 `<user>`, 4코어): `apt install icecc`, `iceccd`(워커) + `icecc-scheduler`. 포트 8765/8766(스케줄러), 10245(데몬). UFW 꺼짐 (README §3 초반, 551–565행).
- 컨테이너: `icecc-create-env /usr/bin/aarch64-linux-gnu-gcc` 로 만든 타르볼을 `ICECC_VERSION` 으로 넘긴다 → 원격에 크로스 컴파일러 설치 불필요.
- 컨테이너 재시작 뒤 로컬 데몬: `iceccd -d -s <ICECC_SCHEDULER> -N winbuild -m 4 -b /var/cache/icecc -l /tmp/iceccd.log` (로그는 `/tmp`).
- **`build_kernel_icecc.sh` 헤더 규칙 두 개 (반드시 지킴):**
  1. Kconfig 는 **진짜 컴파일러로만**: 먼저 `make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig </dev/null` (CC 지정 없음, `yes '' |` 파이프 금지 — pipefail 에서 141 로 죽음), 그 다음에만 `CC="icecc aarch64-linux-gnu-gcc"`.
  2. **한 트리에서 CC 를 plain ↔ icecc 로 바꾸지 않는다** — kbuild 가 .cmd 의 명령줄 차이로 전부 다시 컴파일한다.
- 데몬이 "살아 있는가"가 아니라 "스케줄러에 **연결돼 있는가**"를 로그(`Connected to scheduler` vs `scheduler dead`)로 본다. 스크립트가 끊겼으면 재시작한다.
- 패키징 `build_deb_icecc.sh` 도 **같은 CC, 같은 ICECC_VERSION** (`bindeb-pkg`, `KDEB_PKGVERSION=1.0`). 다른 CC 로 돌리면 전체 재빌드.
- 외부 모듈(M=)은 같은 gcc 13.3.0 로 plain `make -C /root/kernel ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M=...` (CH §85).
- 우분투 PC 에 닿지 않을 때만 로컬로 떨어지고, **그 사실을 보고한다.**

### 2.4 네트워크
- 노트북: 도크(USB-C, r8152) 유선 **`<LAPTOP_IP>`** — 고정, 우선 사용. Wi-Fi IP 는 DHCP 로 바뀐다(.68→.71, .109→.110 관측).
- 우분투 도우미 PC `<ICECC_SCHEDULER>`, 같은 LAN.
- SSH 안에서 heredoc 을 쓰면 ssh 가 나머지 heredoc 을 stdin 으로 먹는다 → `ssh ... </dev/null`.
- 설치 트리에 빌드 도커 DNS(`192.168.65.7`)가 새면 설치본 apt 가 무한 대기한다 → 트리의 `/etc/resolv.conf` 는 항상 stub 심볼릭 링크로 되돌린다(I18, fix_rootfs.sh 11b).

### 2.5 자격 증명
- (Public copy) The live stick user is `ubuntu`/`ubuntu` (LAN-only, for SSH debugging of the live session). The original section described the author's private SSH helper and has been removed. Never put passwords, Wi-Fi or VPN credentials into the build or the overlay.
---

## 3. 하드웨어 사실과 각 블록에 필요했던 것

### 3.0 드라이버를 살린 방법 (실제로 한 순서)

**Windows 쪽 — 먼저 읽는다 (추측 전에).** 규칙: "추측하기 전에 윈도 설정/드라이버(ACDB, EmuEC)부터 읽는다"(LES 앞으로의 규칙).
| 자료 | 어디서 | 무엇을 얻었나 |
|---|---|---|
| ACPI 표 | Windows 레지스트리 캐시 `HKLM\HARDWARE\ACPI` 에서 DSDT 추출 → `dsdt.aml` → `iasl -d` (`acpi-dump/DSDT_…SDM7280….dsl`). **MSDM 표·`acpi-MSDM.bin` 은 열지 않는다** | 장치 경로·HID·`_SUB C1B3144D`(Hermes2), I2C 주소, GpioIo/GpioInt 핀, OpRegion 필드(EMEC.CHGS, LED1.LEDR), PMGK `_STA=0`(pmic_glink 가 꺼져 있음) |
| 드라이버 패키지 | `driver_export/*/*.inf` 131개 → `docs/windows-driver-catalog.md` | INF 의 hardware ID ↔ DSDT 경로, ServiceBinary, DestinationDirs, HKR 레지스트리 키(예: TFTP 매핑 `Remote = \rfs\msm\mpss\readonly\firmware\image\modem_pr\so\544_3_0.mbn` → 리눅스 펌웨어 배치, notes/driver-export-findings.md), 패널 EDID ID(BOE0868), `ExternalMicBiasNeeded=0` 같은 문자열 |
| 전원·핀 순서 blob | `qcacsp_ss7280…/ADCMResources.bin`(PEP "AeoB") 작은 파서로 해독 | 스피커 전원 순서: SoC gpio81 HIGH → 대기 → LPI 9/6/7 function 2 (notes/speaker-windows-analysis.md) |
| 오디오 교정 DB | `acdb_cal.acdb` 의 MTDE/MTDO/POOL 청크 해독 | 유일한 I2S 설정 `I2S_INTF_CFG = {lpaif_type 3 (VA), intf_idx 0 (PRIMARY), sd_line 2 (SD1), ws internal}`, `HW_EP_MF = {48000, 16 bit, 2 ch}` (CH §52d) — 스피커를 푼 열쇠 |
| .sys 정적 해독 | radare2 5.5(컨테이너, 프로젝트 `emuec`), Docker 가 죽었을 땐 capstone/pefile 스크립트 | EmuEC.sys: 논리 I2C 대상표(0x140047470), GPIO 표, PDIC 16비트 레지스터 맵, 0x4E 경로 스위치, "Forced C path off", PS8743B 모드 표, BQ25710 설정(notes/typec-s2mm006-re.md). qcaucd7280.sys: MIC BIAS 는 실행 중 1000–2850 mV, 고정값 없음(I-MIC3). 키보드 필터/EC2(notes/samsung-keyboard-drivers.md, samsung-ec-drivers.md) |
| 기기 관리자 | 사용자 Windows 에서 `win-probe.ps1` 등 | 장치 열거, 패널 식별(README §3.94) |

**리눅스 쪽 — 만들고 1회 부팅으로 재본다.**
1. **업스트림 드라이버와 DT binding 을 고른다.** 없는 것만 새로 쓴다. 예: 영상 = `venus`(iris 대신), 표시 = `msm` DPU(+패치), 소리 = AudioReach `q6apm`/`sc8280xp` 기계 드라이버 + 토폴로지, LED = `leds-qcom-lpg` multi-led/단색, 충전 표시 = `gpio-charger`(gpio19) + `sbs-battery`. 새로 쓴 것은 PDIC(`s2mm006`)과 키보드 보조(`hid-book3go-kbd`)뿐.
   DT 노드는 "묶일 드라이버가 있을 때만" 만든다(pmic_glink 노드 가설은 DSDT `_STA=0` 로 반증, I2I §3).
2. **DTS 를 쓰거나 패치한다**: 새 overlay `.dtsi` 또는 `#include` 로 기존 변형을 확장한 새 `.dts`(항상 현재 기본 DTB 의 소스 위에). `book3go,dtb-name` 을 새 이름으로.
3. **컨테이너에서 빌드**(§4.6), 설치본에 `/boot/dtbs/` 로 복사, `/etc/grub.d/43_book3go_test` 에 1회 항목 → `update-grub` → `grub-reboot <id>` → 재부팅.
4. **재부팅 전에 실시간으로 할 수 있는 것은 다 한다**: 모듈 파라미터, sysfs, 믹서 경로 쓰기, 유닛, 패키지.
5. **증거로 판정한다** — 블록별로 판정을 가른 것:
   | 블록 | 판정 증거 |
   |---|---|
   | 스피커 | DSP 오류 코드 `1001006`(I2S 설정 거부) 유무, `gpio81` HIGH, `QUI_MI2S_IBIT en=1 1.536 MHz`, aplay rc, **그리고 사람 귀**(좌 700 Hz / 우 1000 Hz) |
   | 마이크 | 녹음 rms(정확히 0 = 채널이 틀림), 두 채널 상관(99.87% = 마이크 1개), **읽기 전용 DAPM debugfs 위젯 상태**(WCD "DMIC1" 에 입력 원천 없음 → 스트림 0 프레임), `All ports busy`(-16) |
   | HDMI 화면 | `dpu_rm_reserve -119`, `drm.debug=0x16` 의 atomic check 줄("unable to find appropriate mixers", "switching CRTC directly"), DPU 상태(LM 할당), mutter "Page flip failed" 유무 |
   | HDMI 소리 | `-110`(APM/PRM 멈춤), "audio comp timeout", 뽑기 전후 쓰기 횟수, 재생 중 뽑기/꽂기 시험 |
   | USB-C·충전 | `/sys/class/power_supply/*`(online, current_now, status), PDIC 레지스터 읽기(0x11 CC_STATUS0, 0x1C 경로, PDO), BQ25710 IIN, 사람 눈(LED), `lsusb -t` 5000M, r8152 링크 |
   | 영상 | 디코드 5회 연속 PASS(13,824,000 바이트), `failed to suspend`/`skip power collapse` 줄 |
   | ADSP | remoteproc 4개 running, `-2`(펌웨어 없음), `CMD timeout for [1001021]` |
   | 절전 | `suspend_stats success/fail`, logind "Lid closed"→"PM: suspend entry", EFS md5 전후 |
6. 레지스터·debugfs 는 **승인 뒤, 읽기 전용, 대상 한정**만(예: 소리 캡처 경로 레지스터 읽기 전용 승인, DAPM debugfs 파일 하나씩). 금지 목록은 §11.
7. 성공하면 기본 항목(사용자 확인 뒤) → overlay/CHANGES/I2I 기록 → 다음 이미지 소스(fix_rootfs*, DTS, patches/, kernel-modules/).

**새 장치 블록 레시피 (요약)**
1. `docs/windows-driver-catalog.md` 에서 그 기능의 INF 를 찾는다 → hardware ID → DSDT 경로 → `_CRS`(버스·주소·GPIO·IRQ)와 `_STA`.
2. INF 가 가리키는 .sys/.bin/.acdb 를 정적 해독해 **Windows 가 하는 순서**(전원·리셋 펄스·레지스터 값)를 적는다. 비밀 파일(MSDM, DPP)은 건너뛴다.
3. 업스트림에 드라이버/binding 이 있는지 본다. 있으면 DT 만, 없으면 최소 외부 모듈(`kernel-modules/<이름>/`, Kbuild + Makefile)부터.
4. 설치본에서 읽기 전용 확인(버스에 장치가 보이는가: i2c-0/i2c-10 강제 접근은 금지) → 실시간 실험(모듈 파라미터, sysfs).
5. 현재 기본 DTB 위에 시험 DTB → 1회 GRUB 항목 → 증거 표(위 5번)로 판정. 사람만 볼 수 있는 것은 사용자에게.
6. 통과하면 기록 3곳 + 이미지 소스 반영 + verify 검사와 must-fail fixture.

### 3.1 DT/DTS
- 본체: `sc7280-samsung-galaxybook3go.dts`. **`sc7280-idp.dts` 골격에서 출발**, herobrine/`sc7280-chrome-common.dtsi` 는 쓰지 않는다(ChromeOS EC·Chrome 부트로더 메모리 보호를 가정하기 때문). 칩 = `kodiak.dtsi` + pm7325/pm8350c/pmk8350.
- 근거: Windows ACPI(DSDT, `dsdt.aml`, `iasl -d`)와 장치 관리자, `driver_export` 의 Windows 드라이버 해독, 그리고 부팅 측정. EC 는 Windows 드라이버 속 에뮬레이트 EC("SAM0604", EmuEC.sys)다.
- 변형은 `#include` 사슬로 쌓는다: …`-modem-audio-rtc` → `-typec` → `-typec-spk3b` → **`-chgled-nodp`**(typec + spk3b 핀 LPI 8 + pdic1 `reset-gpios = <&tlmm 78 GPIO_ACTIVE_HIGH>` + 단색 LED 둘) → **`-chgled`**(+ DP dai-link). r111 기본 blob 은 `-chgled`, 설치본 기본 DTB(md5 7c90c0c1)와 이름·phandle 외 동일함을 `evidence/r111/dtb-equivalence*.txt` 로 증명.
- 각 DTB 는 `book3go,dtb-name` 속성으로 자기 이름을 가진다(부팅 후 `/proc/device-tree` 로 어느 DTB 인지 확인).
- `qcom,no-alarm` 을 뺀 blob(RTC 알람 가능)은 `modem-rtc`, `modem-audio-rtc` 둘뿐이다(verify 26f).
- **.dts 가 바뀌면 step7 전에 DTB 를 다시 만든다**(r110 사고: deb 에 옛 DTB, README §3.123).
- 시험 DTB 는 **항상 현재 기본 DTB 위에** 만든다(txmic 시험 DTB 가 옛 기본에서 만들어져 reset-gpios 가 빠졌고 그 부팅에서 HDMI 가 안 잡혔다, LES §4).

### 3.2 모뎀·EFS (가장 위험한 블록)
- MPSS 는 rmtfs 공유 메모리 `rmtfs@a0800000 reg=<0 a0800000 0 300000>`, **vmid 없음**(R109-PLAN, build.log 확인 줄).
- `rmtfs -r`(읽기 전용)로만 띄운다. `book3go-modem` + 유닛 `book3go-rmtfs-ro` / `book3go-modem` / `book3go-modem-guard`, 커널 인자 `book3go.modem=on` 게이트(I4).
- guard 는 120초마다 EFS LUN ro=1 과 modemst1/modemst2/fsg/fsc 전체 md5 를 재고, 어긋나면 SAFETY FAIL + 모뎀 정지(README §3.123).
- EFS 파티션은 **별도의 12 MiB 디스크**(당시 `sdf`)에 있다. 설치기 앞에서 `book3go-protect-luns` 가 읽기 전용으로 막는다. 설치 때 사용자는 **111 GiB 디스크**를 고른다(CH §84).
- 대역 인식에는 모뎀이 TFTP 로 요청하는 RF 파일이 필요하다: `firmware-extra/modem_pr/`(151개) + `kodiak/qdsp6m.qdb` → `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/`, MANIFEST.md5 대조(fix_rootfs.sh 9k2b, I21). **비공개 파일.**
- tqftpserv 요청 로그를 보려면 `stdbuf -oL` drop-in(26.04 의 stdbuf 는 uutils, I22).
- ModemManager 는 기본 꺼짐. 모뎀 쓰기 명령은 사용자 허락이 따로 필요하다(online 1회만 허락된 적 있음, r110).

### 3.3 영상 코덱: venus 를 쓰고 iris 를 끈다
- `qcom_iris`(gen1)는 sc7280 에서 stream-off 의 `HFI_CMD_SESSION_FLUSH` 에 펌웨어가 무응답 → 이후 전부 무응답(5회 중 1회 성공). PC_READY 대기 연장·전원 유지 우회는 효과 없음(CH §29B, §36).
- 같은 DT·같은 삼성 펌웨어로 **venus 는 5/5**. 그래서 `CONFIG_VIDEO_QCOM_IRIS=n`, `CONFIG_VIDEO_QCOM_VENUS=m`, udev 70-book3go-v4l2.rules 에 `qcom-venus-decoder*/encoder*` 줄(I23).
- 판정은 `v4l2-ctl` H.264 1280x720 10 프레임(`clip.h264`) 출력 13,824,000 바이트.
- "iris 분쟁을 해소하지 마라"(AGENTS.md §3, README §3.104.8)는 과거 기록 논쟁에 관한 금지다 — 기록만 한다.

### 3.4 USB-C: S2MM006 PDIC ×2 + PS8743B + BQ25710 + SBS 게이지 (notes/typec-s2mm006-re.md)
| 장치 | 버스 | 주소 | 역할 |
|---|---|---|---|
| S2MM006 PDIC 포트 0 (왼쪽) | i2c-1 (QUP0 SE1) | 0x33 | PD 컨트롤러 |
| S2MM006 PDIC 포트 1 (오른쪽) | i2c-3 (QUP0 SE3) | 0x33 | PD 컨트롤러, DP 포트 |
| PS8743B | i2c-8 (a80000) | 0x10 | USB3/DP mux·redriver, 오른쪽 포트만 |
| BQ25710 | i2c-10 | 0x09 | 충전 칩 |
| SBS 게이지 | i2c-10 | 0x0b | 배터리 (`sbs-10-000b`) |
- 리눅스 드라이버가 없었다. Windows EmuEC.sys 를 정적 해독(radare2/capstone)해 **외부 모듈 `kernel-modules/s2mm006`** 를 만들었다.
- PDIC 레지스터는 16비트 빅엔디안 주소. 충전 경로 스위치는 GPIO 가 아니라 PDIC `0x4E`: `0x00` 모두 끔, **`0x12` 소비(충전) 켬, `0x09` 공급 켬**(실측으로 교정), 확인은 `0x1C`.
- gpio77/78 은 PDIC OM/리셋 선. gpio19 = AC present(gpio-charger).
- 버전 계보(CH §51b–§85): v2(재무장·debounce·15 V PDO) → v2.1(0 V 쓰기 금지) → v2.2(PS8743B flip 수정, USB3 복구) → v2.3(파라미터 dp) → v2.4(rekick, **효과 없음**) → **v2.5**(프로브 때 파트너가 있으면 gpio78 리셋 펄스, Windows 와 같은 순서; DTS pdic1 `reset-gpios`) → **v2.6**(쉬는 포트의 충전 경로 끔 "forced C path off", 오른쪽 충전 해결, 소스 md5 `8eb68248f3226252779ce0caae49ceb3`).
- 모듈 옵션 `/etc/modprobe.d/s2mm006.conf` = `charger=1 dp=1`.
- 알려진 남은 현상: 부팅 때 모니터가 hpd 0 뒤 hpd 1 을 다시 안 보내면 다시 꽂기로 복귀(한 번 관측, 재발 시에만 HPD 재조회 추가, CH §76c/§79).
- 안전선: 배터리 충전 전압·전류는 게이지 요청값 이하, 45 °C 초과 시 중단.

### 3.5 DP alt mode 와 msm DPU 패치
- 외장 출력은 오른쪽 USB-C DP alt mode 뿐이다(HDMI 커넥터 없음, 도크가 DP→HDMI). HPD 는 PDIC VDM(0xBA0 DP status)로 온다.
- **-119 로 화면 거부의 원인**(notes/hdmi-dpu-mixer-analysis.md): 섞개(LM) 쌍이 LM_2/LM_3 하나뿐인데 1920 폭 화면이 LM 두 개를 요구하고 패널이 그 쌍을 쓰고 있었다. 게다가 Xorg 가 모든 CRTC 에 identity CTM 을 걸어 하나뿐인 DSPP 까지 요구했다.
  - **0010** `dpu_crtc.c`: identity CTM/선형 감마면 DSPP 를 요구하지 않음.
  - **0011** `dpu_rm.c`: DSPP 없는 LM 우선 + `dspp_to_crtc_id[0]` 덮어쓰기 버그 수정.
  - **0012** `dpu_crtc.c`: LM 쌍이 없고 hdisplay ≤ max_mixer_width 면 LM 1개로 물러섬. 이후 모드 설정마다 나오는 "-119" 한 줄은 **무해한 잡음**.
- **GNOME(Wayland) 144 Hz DP + 패널 동시 사용 시 멈춤**(CH §83): mutter 가 주 평면을 다른 CRTC 로 옮기려다 DRM 이 "switching CRTC directly" 로 거부.
  - **0016** `dpu_kms.c`: 주·커서 평면의 `possible_crtcs` 를 자기 CRTC 하나로 묶음. msm.ko md5 `99da52405221975751724867c93d4a5e`.
- 도크 DPCD 1.1, 5.4 Gbps × 2 레인 → HBR3 불가. 144 Hz 는 18 bpp 로만(사용자 선택).

### 3.6 오디오 (AudioReach, q6apm/q6prm, 토폴로지 필수)
- 경로: LPASS ADSP 의 AudioReach 그래프. **토폴로지 바이너리 없이는 카드가 안 생긴다.**
- **스피커**(I24b, CH §52d–§52f): Windows ACDB 해독 결과 **LPAIF VA / PRIMARY / SD1** 인터페이스(DSP 포트 QUINARY_MI2S_RX, LPI I2S1). LPAIF/QUINARY 변형 A/B/C 는 모두 DSP 거부(1001006).
  - 토폴로지 **E**: `topology-src/B3G-SPK-LPI-E.m4` → tplg md5 e5978c17…, 부팅 인자 `firmware_class.path=…book3go-spk3e` 로 로드.
  - 커널: **0009**(`sc8280xp.c` 에 `.mi2s_bclk_enable = true`). **0013 은 불필요**(넣지 않는다).
  - DT 핀: spk3-overlay + LPI 8. 앰프 enable gpio81.
- **마이크**: VA DMIC4/5(LPI 12/13). 두 채널이 99.87% 같다 → 물리 마이크 1개. DMIC6/7 을 녹음하면 정확히 0(배선 없음).
- **UCM v4**: `usr/share/alsa/ucm2/conf.d/qcs6490/SAMSUNGELECTRONICSCO.LTD.-GalaxyBook3Go5G-1.0-NT345XPA_K14AS.conf` + `Samsung/GalaxyBook3Go/HiFi.conf`.
  경로는 verb 에(v3), HDMI1 장치는 `ControlExists "DP0 Jack"` 조건(v4).
- **WirePlumber**: 카드가 생길 때까지 대기(`book3go-wait-audio.conf` + `wait-audio-card.sh`, WirePlumber 가 카드보다 3초 먼저 떠서 Dummy Output 이던 문제), `52-book3go-follow-default.conf`(restore-target=false, follow-default-target=true), `53-book3go-bt-autoswitch.conf` + `/usr/share/wireplumber/scripts/book3go-bt-autoswitch.lua`.
- **initramfs 훅 `book3go-no-q6v5-pas`**: initrd 에 `qcom_q6v5_pas` 가 펌웨어 없이 들어가면 ADSP/CDSP 가 -2 로 못 뜬다(CH §52c). initramfs 를 다시 만들면 remoteproc 4개(modem/adsp/cdsp/wpss)가 켜졌는지 본다.
- 부팅 때 가끔 `qcom-apm CMD timeout for [1001021]`(APM_CMD_GET_SPF_STATE) → 카드 없음. 알려진 ADSP 부팅 흔들림, 재부팅으로 해결.
- `alsa-base` 패키지의 `install snd …` 줄이 이 커널에서 실패해 wcd938x 가 안 올라온다 → install 줄 주석 + dpkg-divert(§7, §8).

### 3.7 HDMI 소리 수명 (0014 / 0015 / 0015b)
- DT: `&sound` 에 `dp-dai-link`(`DISPLAY_PORT_RX_0` → `&mdss_dp`), `mdss_dp` 에 `#sound-dai-cells = <0>`.
- 문제: 재생 중 HDMI 를 뽑으면 DSP APM/PRM 이 멈춰(-110) 스피커까지 모든 소리가 죽었다.
- **0014 v3** (`sc8280xp.c`): 잭 알림으로 스트림 정지, 실행 중 뽑은 뒤에만 prepare 거부(v1 은 부팅 때도 거부해 Dummy Output).
- **0015** (`dp_display.c` + `sc8280xp.c`): DP PHY/링크를 끄기 **전에** 소리 해제 알림 + DSP DP 그래프 정지·닫기.
- **0015b** (`q6apm-dai.c`): PREPARED/RUNNING 이 아닌 스트림에는 DSP 쓰기 금지(0015 만으로는 멈춘 스트림에 ~2100번 쓰기 폭주 → 멈춤).
- 시험 2(2026-09-27 14:56) 통과: 뽑기 → 스피커, 다시 꽂기 → 2초 안에 HDMI, 멈춤 없음(CH §76–§76c).

### 3.8 키보드
- 내장 키보드(HID-over-I2C, 0cf2:9028)가 태블릿 패드로 태그됨 → `61-book3go-keyboard.rules`, `KERNEL=="input*|event*"`(부모 inputN 까지), `ID_INPUT_TABLET/_PAD` 제거(I9).
- Fn+F5(터치패드)는 Ctrl+Win+F24(스캔 70073) → hwdb `61-book3go-keyboard.hwdb` 로 F21(XF86TouchpadToggle). **hwdb 는 빌드 chroot 에서 컴파일하지 않는다**(qemu 에서 105바이트 빈 hwdb.bin) → 부팅 때 `systemd-hwdb-update`, 첫 부팅 경쟁은 `book3go-kbd-retrigger.service`(inputN·eventN 두 번 trigger)(I10–I12).
- 밝기: `62-book3go-backlight.rules`(video 그룹 쓰기), late-command 로 sudo 사용자를 audio,video,render 에 추가(I13, I14).
- **hid-book3go-kbd**(외부 모듈, `kernel-modules/hid-book3go-kbd/`, 소스 md5 083fd13d…): 제조사 보고서 5(0xFF7F: BF/BC/BD) → BF = KEY_DISPLAYTOGGLE + bl_power 토글, BC/BD = KEY_FN_ESC + sysfs fn_lock. `HID_QUIRK_INPUT_PER_APP` 필수. `modules-load.d/book3go-kbd.conf`(I-KBD).

### 3.9 충전 LED (notes/charge-led-analysis.md, CH §69)
- LED 는 **PM8350C LPG** 3색(LPG 1 빨강, 2 초록, 3 파랑 — 사용자가 눈으로 확인). 리눅스엔 노드가 없었고 LPG 드라이버가 부팅 때 껐다.
- r111(v2, 사용자 요청): `&pm8350c_pwm` 아래 **단색 LED 둘** — `led@1` 빨강 트리거 `sbs-10-000b-charging`, `led@2` 초록 트리거 `sbs-10-000b-full`. 백라이트 채널 4 는 그대로.
- 부팅 직후 첫 동기화가 불을 안 켠다 → `book3go-chgled.service` 가 트리거를 다시 건다(udev 규칙 방식은 실패).
- 초록은 게이지의 Full 플래그 기준이라 98%에서도 켜질 수 있다(정상).

### 3.10 덮개·절전
- s2idle. 덮개 스위치는 gpio-keys `SW_LID`, 도크 유무와 무관하게 정상.
- `/etc/systemd/logind.conf.d/20-book3go-lid-suspend.conf`: HandleLidSwitch=suspend, ExternalPower=suspend, Docked=ignore(외장 모니터가 있으면 Docked). 전원 키는 ignore(10- 파일).
- `/usr/lib/systemd/system-sleep/book3go-efs`: 절전 전후 EFS md5 비교(바뀌면 경고). **verify.sh:1395 가 옛 `HandleLidSwitch=ignore` 를 기대하므로 갱신 대상**(R111-PLAN).
- RTC 깨우기는 `qcom,no-alarm` 없는 DTB 에서만. 기본 cmdline 에서 panic/디버그 인자 제거. `clk_ignore_unused pd_ignore_unused` 제거는 시험 항목(noclkig, 미실행).

### 3.11 zram / Vulkan / mpv (I-GFX, notes/graphics-audit.md)
- RAM 3.3 GB 가 약점. `book3go-zram`(크기 = RAM, zstd 우선) + `/etc/sysctl.d/99-book3go-swap.conf`(swappiness 180, page-cluster 0), 커널 `CONFIG_ZRAM_BACKEND_ZSTD=y`.
- `mesa-vulkan-drivers`(turnip), `vulkan-tools`. GPU 상한 550 MHz(퓨즈 등급) — **올리지 않는다.**
- 하드웨어 디코드 경로는 **mpv + yt-dlp** 뿐(`/etc/mpv/mpv.conf`: `hwdec=v4l2m2m-copy`, H.264 ≤1080p). Chrome/Falkon 은 VA-API 만 → 소프트웨어. `chrome://gpu` 의 "Hardware accelerated" 는 증거가 아니다 — `lsof /dev/video*` 로 확인.

---

## 4. 커널

### 4.1 기반
- `/root/kernel` git 트리, release `7.3.0-rc3-dirty`. 버전을 올릴 때는 `KERNEL-BUMP-CHECKLIST.md` 를 순서대로 밟는다(KREL 은 많은 곳에 박혀 있다).
- 설치 커널 = 라이브 커널: `build_deb_icecc.sh` 가 **같은 트리**에서 deb 를 만들고 step7 이 deb 안 config 와 `/root/kernel/.config` 의 차이가 0 줄인지 검사한다(옛날 별도 빌드 deb 는 87개 옵션이 달라 SIMPLEDRM 이 꺼진 채 설치돼 검은 화면이었다).

### 4.2 config 게이트 (r111build.sh preflight 가 grep 으로 강제)
- `# CONFIG_VIDEO_QCOM_IRIS is not set` (VENUS=m 유지)
- `CONFIG_INPUT_UINPUT=m`
- `CONFIG_ZRAM_BACKEND_ZSTD=y`
- 변경은 `scripts/config` + `olddefconfig`(진짜 CC) 후 grep 게이트. step7 이 SIMPLEDRM/SYSFB_SIMPLEFB/PSTORE/ZRAM 줄을 찍는다.
- 참고: `CONFIG_EXFAT_FS` 는 꺼져 있어 exFAT 은 FUSE(exfat-fuse, exfatprogs)로 쓴다(I32). `CONFIG_DM_MULTIPATH` 도 꺼져 있어 multipath-tools 를 두 트리에서 purge 한다(I1).

### 4.3 이번 라운드 패치 스택 (순서대로, `patches/`)
| 순서 | 파일 | 대상 | 목적 |
|---|---|---|---|
| 1 | `0009-book3go-sc7280-mi2s-bclk.patch` | sound/soc/qcom/sc8280xp.c | MI2S 비트클럭 켜기(스피커) |
| 2 | `0010-drm-msm-dpu-no-dspp-for-identity-ctm.patch` | dpu_crtc.c | HDMI -119 |
| 3 | `0011-drm-msm-dpu-rm-prefer-lm-without-dspp.patch` | dpu_rm.c | HDMI -119 |
| 4 | `0012-drm-msm-dpu-fallback-to-single-lm.patch` | dpu_crtc.c (0010 위) | HDMI -119 |
| 5 | `0014-book3go-dp-unplug-stop-stream.patch` (v3) | sc8280xp.c | HDMI 소리 뽑기 |
| 6 | `0015-book3go-dp-unplug-audio-teardown-before-link-off.patch` | dp_display.c + sc8280xp.c | HDMI 소리 뽑기 |
| 7 | `0015b-book3go-q6apm-dai-no-writes-when-stopped.patch` | qdsp6/q6apm-dai.c | HDMI 소리 뽑기 |
| 8 | `0016-drm-msm-dpu-bind-primary-cursor-plane-to-crtc.patch` | dpu_kms.c | GNOME 두 화면 멈춤 |
- **0013(`book3go-quinary-s32`)은 넣지 않는다.** preflight 가 "0013 not applied" 를 reverse dry-run 으로 확인한다.
| 9 | `0017-drm-msm-adreno-gmu-stub-driver-for-sync-state.patch` (r115) | adreno_device.c | GMU 에 빈 드라이버 → gcc/gpucc sync_state 완료 |
- **0017 복구:** 문제가 생기면 부팅 명령줄에 `msm.gmu_sync_stub=0` → r114 동작(빈 드라이버 없음), 다시 빌드 불필요 (README §3.144).
- r111 에서 0016 은 커널 본 빌드 뒤에 확정돼 **늦은 단계**(`r111-late.sh`)에서 `/root/hdmiboot/msm-0016.ko`(md5 99da5240…)를 `updates/msm/` 에 넣었다. 다음 라운드에서는 처음부터 스택에 넣는다.
- 0001–0008(q6apm START 경로, lpass 클럭 drvdata, qrtr-ns 재시도, 패널 BOE 0x0868, 계측 등)은 이전 라운드(r95–r104)에 트리에 들어갔다. 어느 것이 트리에 남아 있고 어느 것이 계측 전용인지는 README §3.105–§3.110 과 `/root/kernel` 의 `git status` 로 확인하라(이 문서는 그 상태를 다시 확인하지 않았다).
- 게이트 방식(`gate-must-read-what-it-protects`): 적용 뒤 **각 패치를 reverse dry-run** 하고, 스택 전체를 되돌리면 HEAD 와 같은지 `cmp` 한다(r111build.sh preflight). 내용 grep 만으로 지키지 않는다 — 트리는 맞는데 패치 파일이 낡은 경우(r104 의 0007)를 못 잡는다.

### 4.4 외부 모듈과 `updates/`
- `hid-book3go-kbd`, `s2mm006`(v2.6): `make -C /root/kernel ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M=<사본> modules` → `aarch64-linux-gnu-strip --strip-debug` → `modinfo -F vermagic` 확인 → 두 트리 `/lib/modules/<KREL>/updates/` → `depmod -a <KREL>`.
- **패치한 트리 내 모듈도 `updates/` 에 사본을 둔다**(msm, q6apm-dai, snd-soc-sc8280xp, venus-core/dec/enc). 커널 패키지를 재설치해도 `kernel/` 만 바뀌고 depmod 는 `updates/` 를 먼저 찾는다(CH §82).
- 확인: `modinfo -k <KREL> -n <mod>` 가 전부 `*/updates/*` 를 가리켜야 한다(r111-late.sh late-3).
- s2mm006 은 initrd 에 없다. msm 이 initrd 에 들어가면 그 msm.ko 가 0016 판인지 `unmkinitramfs` 로 꺼내 md5 확인.

### 4.5 커널 빌드 — 명령 그대로 (컨테이너 안, `docker exec kernelbuild bash -lc "…"`)

**① 현재 상태 기록** (KERNEL-BUMP-CHECKLIST.md §0)
```sh
cd /root/kernel
git describe --tags --always
git status --porcelain
md5sum .config
make -s ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- kernelrelease   # 7.3.0-rc3-dirty
```

**② config 게이트** (R111 PLAN: `scripts/config` + olddefconfig 후 grep)
```sh
scripts/config --disable VIDEO_QCOM_IRIS --module VIDEO_QCOM_VENUS \
               --module INPUT_UINPUT --enable ZRAM_BACKEND_ZSTD
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig </dev/null
grep -qx '# CONFIG_VIDEO_QCOM_IRIS is not set' .config
grep -qx 'CONFIG_INPUT_UINPUT=m' .config
grep -qx 'CONFIG_ZRAM_BACKEND_ZSTD=y' .config
```
(`scripts/config` 줄은 계획서의 방식을 그대로 옮긴 것이고, 정확한 인자 순서는 기록에 없다. 게이트 grep 세 줄은 r111build.sh preflight 원문.)

**③ 패치 적용 순서와 역적용 검사**
- r111 에서는 `dp_display.c` 에 0015 의 dp 조각만 남아 있어 먼저 HEAD 로 되돌린 뒤 스택을 순서대로 적용했다(R111 PLAN). 적용 자체의 명령줄은 기록에 없다 — 표준 형태는 다음과 같다:
```sh
git checkout -- drivers/gpu/drm/msm/dp/dp_display.c          # 필요할 때만
for p in 0009 0010 0011 0012 0014 0015- 0015b 0016; do
    patch -p1 --forward < /root/port/patches/${p}*.patch
done
```
- 검사(r111build.sh preflight 원문): 대상 파일만 임시 디렉터리에 뽑아 **역순으로 되돌리고 HEAD 와 같은지** 본다.
```sh
T=$(mktemp -d); F="sound/soc/qcom/sc8280xp.c drivers/gpu/drm/msm/dp/dp_display.c drivers/gpu/drm/msm/disp/dpu1/dpu_crtc.c drivers/gpu/drm/msm/disp/dpu1/dpu_rm.c"
(cd "$K" && tar cf - $F) | tar xf - -C "$T"
for n in 0015- 0014 0012 0011 0010 0009; do p=$(ls $PORT/patches/${n}*.patch); (cd "$T" && patch -R -s -f -p1 --no-backup-if-mismatch < "$p"); echo "reverse ok $(basename $p)"; done
for f in $F; do git -C "$K" show HEAD:$f | cmp -s - "$T/$f"; done; rm -rf "$T"; echo "stack returns to HEAD"
(cd "$K" && patch --dry-run -R -s -f -p1 < $PORT/patches/0015b-*.patch) && echo "0015b reverse ok"
(cd "$K" && ! patch --dry-run -R -s -f -p1 < $PORT/patches/0013-*.patch >/dev/null 2>&1) && echo "0013 not applied"
```
  0016 은 늦은 단계에서 `(cd /root/kernel && patch --dry-run -R -s -f -p1 < "$PORT/patches/0016-…patch")` 로 확인(r111-late.sh).
  패치 파일은 트리에서 다시 떠서 `patches/` 에 두고, 트리를 고친 뒤 **패치 파일도 갱신했는지** reverse-apply 로 확인한다(r104 0007 사고).

**④ 빌드** (`build_kernel_icecc.sh`, 인자 없으면 `Image dtbs`)
```sh
bash /root/port/build_kernel_icecc.sh Image dtbs modules 2>&1 | tee /root/r111-kernel.log; echo "RC=${PIPESTATUS[0]}" >> /root/r111-kernel.log
```
스크립트 안에서 일어나는 일(원문):
```sh
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig </dev/null        # 1/2 진짜 CC 로 Kconfig 동기화
iceccd -d -s "$SCHED" -N winbuild -m 4 -b /var/cache/icecc -l /tmp/iceccd.log  # 연결 끊겼을 때만 재시작
export ICECC_VERSION=${ICECC_VERSION}
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CC="icecc aarch64-linux-gnu-gcc" $TARGETS -j8   # 2/2 로컬 4 + 원격 4
```
(`RC=` 줄을 남기는 tee 형태는 preflight 가 `tail -1 /root/r111-kernel.log | grep -qx 'RC=0'` 을 보기 때문이다. 정확히 어떤 셸 줄로 남겼는지는 기록에 없다.)

**⑤ 두 트리에 설치** (`LIVE=/root/rootfs26 INST=/root/install-rootfs26 bash install_kernel.sh`) — 원문 핵심:
```sh
make -s -C "$K" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- INSTALL_MOD_PATH="$R" INSTALL_MOD_STRIP=1 modules_install
cp "$K/arch/arm64/boot/Image" "$R/boot/vmlinuz-$KREL"; cp "$K/System.map" "$R/boot/System.map-$KREL"; cp "$K/.config" "$R/boot/config-$KREL"
chroot "$LIVE" env PATH=$CHPATH depmod -a "$KREL"
chroot "$LIVE" env PATH=$CHPATH update-initramfs -c -k "$KREL"
cp "$K/arch/arm64/boot/Image" "$ISO/casper/vmlinuz"; cp "$LIVE/boot/initrd.img-$KREL" "$ISO/casper/initrd"
```
옛 vmlinuz/initrd/모듈 트리는 지운다(KREL 이 비면 즉시 실패).

**⑥ deb** (`build_deb_icecc.sh`, 같은 CC)
```sh
export ICECC_VERSION=${ICECC_VERSION}
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CC='icecc aarch64-linux-gnu-gcc' -j8 KDEB_PKGVERSION=1.0 bindeb-pkg
# → /root/linux-image-$KREL_1.0_arm64.deb, /root/linux-headers-$KREL_1.0_arm64.deb
```
step7 이 deb 안 `config-*` 와 `/root/kernel/.config` 의 `^CONFIG_` 줄 차이가 **0** 인지 확인하고, 설치 트리 dpkg 에 등록(`dpkg -i --force-confnew`), 로컬 저장소 3곳을 교체한다.

**⑦ 외부 모듈** (r111build.sh `extmod` 원문)
```sh
MK="make -C /root/kernel ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu-"
for m in hid-book3go-kbd s2mm006; do
    rm -rf /tmp/em-$m; cp -a "$PORT/kernel-modules/$m" /tmp/em-$m
    $MK M=/tmp/em-$m modules
    cp /tmp/em-$m/$m.ko /root/r111-extmod/
    aarch64-linux-gnu-strip --strip-debug /root/r111-extmod/$m.ko
    modinfo -F vermagic /root/r111-extmod/$m.ko      # 트리의 KREL 과 같아야 한다
    md5sum /root/r111-extmod/$m.ko
done
modinfo -F parm /root/r111-extmod/s2mm006.ko
```
배치: 두 트리 `/lib/modules/$KREL/updates/` + `depmod -a`, `modules-load.d/book3go-kbd.conf`, `modprobe.d/s2mm006.conf`(`charger=1 dp=1`). 소스 md5 게이트: s2mm006.c `8eb68248…`(v2.6), hid-book3go-kbd.c `083fd13d…`.
설치본에서 한 모듈만 바꿀 때는 트리 안 모듈도 같은 방식: `make M=drivers/gpu/drm/msm modules`(W=1) → `updates/msm/msm.ko` → depmod → msm 이 initrd 에 있으면 `update-initramfs -u`(CH §83).

### 4.6 DTB 빌드와 동등성 증명
- 커널 kbuild 로 만든다(= cpp + dtc, `-@` 없음). DTS·overlay 를 커널 트리로 복사한 뒤 타깃 하나씩(rebuild_image.sh step 1, step7 7b 원문):
```sh
KD=/root/kernel/arch/arm64/boot/dts/qcom; DTS=sc7280-samsung-galaxybook3go
cp "$PORT/$DTS.dts" "$KD/"
for v in modem modem-audio modem-audio-rtc modem-audio-rtc-typec modem-audio-rtc-typec-spk3b chgled-nodp chgled; do cp "$PORT/$DTS-$v.dts" "$KD/"; done
for o in "$PORT"/*-overlay.dtsi; do [ -f "$o" ] && cp "$o" "$KD/"; done
make -s -C /root/kernel ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- "qcom/$DTS-$v.dtb"
fdtget -t s "$KD/$DTS-$v.dtb" / book3go,dtb-name     # = "$v" 여야 한다
```
  `#include` 는 kbuild 의 cpp 경로(`dt-bindings/…`, `kodiak.dtsi`, `pm7325.dtsi`, `pm8350c.dtsi`, `pmk8350.dtsi`)로 풀린다. 새 DTB 는 `arch/arm64/boot/dts/qcom/Makefile` 에 한 줄이 필요하다(KERNEL-BUMP-CHECKLIST §1 "필수" 항목).
- 설치본에서 fdtput 으로 만든 blob 을 소스로 옮겼을 때는 **디컴파일 + diff** 로 증명한다(evidence/r111/dtb-equivalence.txt): 양쪽 `dtc -I dtb -O dts -s`, phandle 번호 차이는 node path 로 매핑(norm.py)해 지우고 남는 "진짜 차이"가 `book3go,dtb-name` 한 줄뿐이어야 한다.
- 방법 대조군: 같은 cpp+dtc 로 이미 출하된 blob 을 **바이트 단위로** 재현(modem-audio.dtb 3d8a8e8c… 동일, R111-PLAN §5; -spk 5395af70… 동일, CH §25).
- rebuild_image.sh 는 casper/ 의 모든 .dtb 가 방금 만든 것인지(고아 blob 금지), rmtfs·no-alarm·이름을 `dtc -I dtb -O dts` 로 확인하고, modem-audio-rtc 가 modem-audio 와 정확히 두 줄만 다른지 본다.
- 배치: 라이브 스틱 `casper/*.dtb`(GRUB 항목이 로드), 설치 디스크는 deb `linux-dtb-galaxybook3go`(step7 7b, 현재 `DTBVER=2.2`: `/boot/dtb-$KREL` = 기본 blob, `/boot/dtbs/` = modem, modem-audio-rtc, modem-audio-rtc-typec, chgled-nodp, chgled). autoinstall late-command `apt-get install -y linux-dtb-galaxybook3go` 가 설치 디스크에 깔고, `42_book3go` 가 `search --file` 로 찾는다. **새 내용이면 버전을 올린다**(같은 버전의 새 내용이 1.3 을 낡게 만들었다).

### 4.7 토폴로지 빌드 (m4 → tplg)
- 원천: `github.com/linux-msm/audioreach-topology`(컨테이너 `/root/art`, shallow clone), `alsatplg` 는 apt `alsa-utils`(컨테이너에만). 저장소의 `topology-src/B3G-SPK-LPI-E.m4` 는 QCS6490 Radxa m4 + (Windows ACDB 값으로 고친) QUINARY_MI2S_RX 장치 그래프(LPAIF_INTF_TYPE_VA, I2S PRIMARY, SD1) + VA_CODEC_DMA_TX_0 캡처(QCM6490-IDP.m4 에서).
- 방법 대조군(CH §25): 수정하지 않은 `QCS6490-Radxa-Dragon-Q6A.m4` 를 같은 체인으로 만들면 출하 radxa tplg 와 **바이트 동일**(md5 4fcc72c9…). 이 대조를 먼저 통과시킨 뒤 우리 m4 를 빌드한다.
- 정확한 명령줄은 저장소 기록에 남아 있지 않다. audioreach-topology 의 방식대로 `m4 -I <art> -I <art>/audioreach … B3G-SPK-LPI-E.m4 > x.conf` 후 `alsatplg -c x.conf -o SC7280-GalaxyBook3Go-tplg.bin` 형태이며, **결과 md5 가 `e5978c17…` 와 같아야** 저장소의 E 를 재현한 것이다(`topology-src/SC7280-GalaxyBook3Go-tplg.lpiE-spk-vadmic.bin`). 토큰은 alsatplg 출력에서 HW_IF_TYPE/HW_IF_IDX/SD_LINE_IDX 로 확인(D: 3/0/2).
- 배치: `/usr/lib/firmware/book3go-spk3e/qcom/qcs6490/SC7280-GalaxyBook3Go-tplg.bin`(설치본) + 부팅 인자 `firmware_class.path=/usr/lib/firmware/book3go-spk3e`. 이미지에서는 기본 토폴로지 자리로(fix_rootfs_r111.sh r111-b, 매니페스트는 `usr/lib/firmware/book3go-spk3e`). **실시간 교체 금지**(§11).

### 4.8 initramfs 규칙
- `book3go-no-q6v5-pas` 훅이 두 트리 `/etc/initramfs-tools/hooks/` 에 있어야 하고, 모든 `update-initramfs` 뒤 `lsinitramfs … | grep qcom_q6v5_pas` 가 **비어야** 한다(fix_rootfs_r111.sh r111-h, r111-late.sh 두 번).
- msm 이 initrd 에 있으면 그것은 updates/ 의 패치 판이어야 한다(`unmkinitramfs` 후 md5).
- 빌드 chroot 에서 hwdb 는 컴파일하지 않는다(§3.8).
- 라이브 initrd 는 `install_kernel.sh` 가 만들고 `casper/initrd` 로 복사한다.

---

## 5. 이미지 빌드 파이프라인

### 5.0 시작 전
1. 사용자 승인. 빌드는 승인 뒤에만(R111-PLAN, I2I §4).
2. Windows commit 여유 확인(§2.1). 부족하면 Windows 재부팅을 요청.
3. 호스트 → 컨테이너 동기화: 바뀐 파일을 `docker cp` 로 `/root/port` 에 넣고 **양쪽 md5 대조**.
4. 커널은 드라이버보다 먼저 `build_kernel_icecc.sh Image dtbs modules` 로 빌드(로그 `/root/r111-kernel.log`, 마지막 줄 `RC=0`).
5. **감시 서브에이전트 5개 이상**을 구현 단계부터 띄운다(§5.3).

### 5.1 단계 (r111build.sh 가 운전; 라운드마다 `rNNNbuild.sh` 로 복제)
각 단계는 `evidence/rNNN/steps/<단계>.log` 에 남고, `STATUS.txt` 에 `running:`/`done:`/`FAILED at` 이 적힌다.

| # | 단계 | 하는 일 | 핵심 검사 |
|---|---|---|---|
| 1 | **preflight** | 커널 로그 RC=0, Image 가 config 보다 새것, config 게이트 3줄, 패치 스택 reverse → HEAD, 0015b reverse, 0013 미적용, 모든 스크립트 `bash -n`/`dash -n`, s2mm006.c md5, wifi.txt 에 자격 증명 없음 | 하나라도 틀리면 멈춤 |
| 2 | **instkern** | `install_kernel.sh`: 두 트리 + ISO 에 새 커널·모듈 | KREL 이 비었거나 이상하면 즉시 실패(`rm -rf $R/lib/modules/` 사고 방지) |
| 3 | **deb** | `build_deb_icecc.sh` (같은 icecc CC) | linux-image/headers deb 존재 |
| 4 | **extmod** | 외부 모듈 두 개 M= 빌드, strip, vermagic | modinfo parm |
| 5 | **step7** | `step7.sh`: deb 를 설치 트리 dpkg 에 등록, 로컬 저장소 3곳(/root/local-repo, INST /opt/local-repo, LIVE /var/lib/local-repo) 교체, `linux-dtb-galaxybook3go` deb(DTB 전부) | deb config == 트리 config (차이 0줄), deb 목록에 각 DTB |
| 6 | **fixroot** | `fix_rootfs.sh /root/rootfs26 /root/install-rootfs26` (내부에서 `fix_rootfs_r111.sh` 호출: 섹션 r111-a…h) | 모든 overlay 파일 `put`(md5 일치 시에만 install), 패키지 존재/부재 목록, initrd 에 q6v5_pas 없음 |
| 7 | **late** | `/root/r111-late-ready` 를 기다렸다가 `r111-late.sh "$LIVE" "$INST"` | 늦게 확정된 설치본 수정(0016 msm, s2mm006 v2.6, 업데이트 내성, gdm/스크롤/BT/로캘, hold, 매니페스트) |
| 8 | **mpath** | 두 트리에 multipath 바이너리 없음, kpartx 유지 | |
| 9 | **image** | `rebuild_image.sh`: 모든 DTB 를 현재 소스에서 컴파일, squashfs, MBR 이미지 | squashfs 압축을 `unsquashfs -s` 로 읽어 확인(커널은 ZLIB), 각 DTB 이름·rmtfs·no-alarm 확인, modem-audio-rtc 는 modem-audio 와 정확히 두 줄 차이 |
| 10 | **verify** | `verify.sh`(+ `verify_r111.sh` 섹션 28 을 source) | 0 FAIL, 모든 must-fail fixture 가 실패 |
| 11 | md5 | `md5sum /root/ubuntu-galaxybook3go-live-mbr.img`, 크기 | `ALL STEPS OK` |
| 12 | **audit** | 빌드를 보지 않은 서브에이전트가 이미지를 적대적으로 다시 읽음 | 찾은 결함마다 verify 에 검사 하나 추가 |
| 13 | 인계 | `docker cp` → 호스트 고정 경로에 덮어쓰기, **복사가 끝난 뒤** 양쪽 md5 대조 | README 새 절(md5 + 네 소제목) — 서브에이전트가 씀 |
| 14 | **cleanup** (표준, r116 부터) | `cleanup_round.sh <N>`: 이번 라운드 trash, 이전 라운드의 큰 기준 사본(kinteg/, Image.*, vmlinuz-inst.*, Module.symvers.*, deb.rNNN — 스크립트·fixtures 가 경로를 적은 것은 남김), /tmp 잔여물(tmp.*, mon*, gmu-*, em-*), /root/monE*, 데이터 이미지·도커 ISO 가 아닌 떠 있는 loop 해제 | **handover.ok 가 없으면 거부**(`--selftest` fixture 가 먼저 돈다). 이번 라운드 /root/rN 기준 파일, 모든 kernel.start/kernel.rc 표식, r111-final, extmod, hdmiboot, 트리·커널은 남김. README §3.146 |

### 5.2 재개 지점과 늦은 단계
- `R111_FROM=<단계>` 환경 변수로 그 단계부터 다시 시작한다(앞 단계는 "skip … (resume from …)"). 예: r111 에서 `rebuild_image.sh` 의 diff 가 `set -e`/pipefail 로 죽자 `|| true` 로 감싸고 `R111_FROM=image` 로 재개.
  fixroot 가 낡은 md5 게이트(monitors.xml)로 멈춘 뒤에도 게이트를 고치고 재개했다.
- **늦은 단계(late-overlay gate):** 빌드가 도는 동안 설치본에서 새로 확정된 수정은 `r111-late.sh` 에 **md5 고정 `put`** 으로 추가하고, 준비되면 `/root/r111-late-ready` 를 만든다. 체인을 처음부터 다시 돌리지 않아도 된다. 이 단계의 모든 파일은 `verify_r111.sh` 28h 가 다시 읽는다.
  `r111-late.sh` 는 의도적으로 `set -eu`(pipefail 없음)다 — §9.3.
- 패키지 설치 중 conffile 질문으로 멈추지 않게 `-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold` (시험 rootfs 가 mpv.conf 질문에서 멈췄다).
- chroot 안 온라인 apt: 호스트 resolv.conf 를 잠시 복사하고 `policy-rc.d`(exit 101)를 두었다가, 끝나면 **반드시** stub 링크로 되돌리고 policy-rc.d 를 지운다(trap).

### 5.3 감시자 (5개 이상, 읽기 전용, 3분 간격)
사용자 지시: r108/r109 최소 2개, r110 4개, r111 "변경이 많으니 5개 이상". r111 은 6개로 운영했다:
계획 대조 / 커널·DTS / rootfs·패키지 / 호스트·도커 건강(컨테이너 상태, Docker/WSL 500, Windows commit, 디스크, 입력 파일 md5 불변) / 스크립트 회귀 / 완성 이미지 독립 감사.
- 프롬프트에 **"빌드 완료(ALL STEPS OK 또는 FAIL) 전에는 반환 금지"** 를 쓴다. 그래도 끝나면 즉시 새로 띄워 수를 유지한다.
- **감시자 규칙 (r113–r116 에서 배움):**
  - 표본은 **전경(foreground)** 에서 뜨고, 표본 사이 간격이 눈에 보이게 기록한다(r113 에서 분리 실행한 표본기가 아무것도 안 남겼는데 아무도 몰랐다).
  - 각 감시자는 시작 10분 안에 **표본 두 개**를 메인에게 보여 준다. 메인은 단계 경계마다 표본기가 살아 있는지 본다.
  - 이미지를 열 때는 모든 단계에서 **`losetup -r`**(읽기 전용) — 안쪽 squashfs 까지 포함.
  - 빌드 중에는 **/root 데이터 이미지(.ext4)를 마운트하지 않는다.** r115 verify 때 감시자 마운트가 loop 5개를 잡았다.
  - 비교 기준(baseline)은 **kbuild 전에** 떠 두고 loop 를 떼어 둔다.
- 감시자는 시작/중지/수정을 하지 않는다. 오탐(자기 grep 패턴)은 흔하다 — 증거 줄과 함께 보고하게 한다.

### 5.4 인계 규칙
- 출력 경로 고정: `%USERPROFILE%/Documents\vscode-workspace\book3go-port\ubuntu-galaxybook3go-live-mbr.img`. 옛 이미지는 **보관하지 않고 덮어쓴다.**
- 같은 이름 파일이 있으면 **타임스탬프가 아니라 컨테이너 사본의 md5** 로 어느 것이 새것인지 가린다.
- 사용자에게는 경로·md5·검증 결과만 준다. **USB 기록은 사용자가 Rufus 로 한다** — 기록 스크립트를 만들지 않는다.
- README 에 새 절: 이미지 md5 + 네 소제목 글자 그대로
  `### 지난 이미지와의 차이` / `### 이번 이미지에 추가된 것` / `### 지난 이미지 실기에서 드러난 문제와 수정` / `### 예측`.
  로컬 도우미 스크립트가 `docker cp … .img` 뒤에 이를 확인한다.
- 인계 뒤 **cleanup 단계**(§5.1 14번)를 반드시 돈다. 공간을 실제로 돌려받으려면 가끔 호스트에서: `docker compose down` → Docker Desktop 종료 → `wsl --shutdown` → `compact-docker-vhdx.ps1`(관리자). 컨테이너 안 fstrim 은 .ext4 loop 가 WSL 공유 폴더 위라 "discard not supported" 로 안 된다 — 도커 VM 쪽은 `docker run --rm --privileged --pid=host ubuntu:24.04 nsenter -t 1 -m -- fstrim -av` 가 된다(README §3.146).

---

## 6. 설치본 작업 방식 (현재 기본)

### 6.1 루프
1. SSH 로 설치본에 붙는다(도크 유선 `<LAPTOP_IP>`). **노트북 조작자는 한 번에 한 에이전트.**
2. **재부팅 전에 실시간으로 확인·실험할 수 있는 것은 모두 한다**: rmmod/modprobe(파라미터), sysfs(devfreq, runtime PM, wakeup), 유닛·설정 편집, 패키지 설치, 믹서 경로 설정(읽기 금지는 §11), 펌웨어 bind mount 후 재바인드(단 오디오 토폴로지는 예외 — §11).
3. 재부팅이 필요한 시험(DTB, initrd, 모듈 교체)은 **1회 GRUB 항목**으로: `/etc/grub.d/43_book3go_test`(설치본 전용)에 항목을 만들고 `update-grub` → `grub-reboot <id>` → 재부팅. 실패해도 다음 부팅은 기본으로 돌아온다.
   - 시험 DTB 는 **현재 기본 DTB 위에** 만든다(reset-gpios, 오디오 핀, LED 가 빠지지 않게).
   - GNOME block inhibitor 가 재부팅을 거부하면 `systemctl reboot -i`.
   - 재부팅은 **미리 알린다**(알리지 않은 재부팅은 사고와 구분이 안 된다).
4. 사람이 확인해야 하는 것(소리가 들리나, LED 색, 키 누름, 로그인 화면)만 사용자에게 묻는다.
5. 성공하면 기본 항목 변경(`grub-set-default <id>`)은 **사용자 확인 뒤에만**. 되돌리기 명령을 같이 적는다.
6. 같은 날 기록(§6.2). 이미지 반영은 사용자가 요청할 때 한 번에.

### 6.2 기록 규칙 (사용자 상시 정책, 2026-09-27)
- `installed-overlay/<절대경로>`: 바뀐 파일의 사본(설치본 경로 그대로). 비밀은 넣지 않는다.
- `installed-overlay/CHANGES.md`: 새 절(무엇, 왜, md5, 되돌리기, "FOR THE IMAGE" 대응 위치). 실패한 시도도, 되돌린 것도 쓴다. 번호가 중복된 절(§16·18·19·21·33·41)은 재번호하지 않는다.
- `docs/INSTALLED-TO-IMAGE.md` §2 표에 한 줄(상태: 소스에 반영됨 / 커널 재빌드 필요 / 파일 반입 필요 / 설치본 전용 / 미해결), 실패는 §3 과 `notes/installed-trial-log.md`.
- 교훈은 `notes/lessons-installed-phase.md`, 라운드 계획은 `RNNN-PLAN.md` 부록, 그리고 README 에 문서 동기화 절.
- 패키지 소유 파일을 고치면 **dpkg-divert**, 모듈을 고치면 **updates/**, 그리고 매니페스트 갱신(§8).

### 6.3 현재 설치본 부팅 체인 (I2I §6)
| GRUB id | 역할 |
|---|---|
| `book3go-chgled` | 기본(saved_entry). DP 소리 + 0014v3/0015/0015b, typec + 스피커 핀 + reset-gpios + LED + dp-dai-link, 토폴로지 E |
| `book3go-chgled-nodp` | 예비 0 (DP 소리 없음) |
| `book3go-typec`, `-typec-noreset`, `-typec-nospk` | 예비 |
| `book3go-full` | 옛 기본(modem-audio-rtc) |
| `book3go-wcdtx`, `-wcddmic`, `-noclkig`, `-hbr3`, `-led`, `-txmic` | 1회 시험 전용, 이미지 제외 |
- 되돌리기: `grub-set-default book3go-chgled-nodp`(DP 소리 끔) 또는 `book3go-typec`.
- 설치본 msm.ko 는 `/lib/modules/7.3.0-rc3-dirty/updates/msm/` 의 0016 판, s2mm006 은 v2.6(`updates/`).

---

## 7. GNOME 데스크톱에서 필요했던 것 (I-GNOME, CH §81, §84–§88, fix_rootfs_r111.sh r111-e/f/g, r111-late.sh late-3b)
- 패키지: `ubuntu-desktop-minimal`, `gdm3`, `gnome-shell`, `nautilus`, `ptyxis`, `ibus-hangul`(+ `ibus-gtk3`, `ibus-gtk`), `pipewire-pulse`, `wireplumber`, `gdebi`, 한국어 팩(`language-pack-ko`, `language-pack-gnome-ko`, `fonts-noto-cjk(-extra)`, `hunspell-ko`), `google-chrome-stable`(Google 서명 저장소, keyring md5 고정).
  반드시 **없어야** 하는 것: firefox, falkon, qterminal, snapd, lightdm, slick-greeter, xfce4-session, xfwm4, sddm, lxqt-core, plymouth, xubuntu-default-settings, fcitx5.
- 표시 관리자: `/etc/X11/default-display-manager` = `/usr/sbin/gdm3`, `display-manager.service` → `gdm.service`, debconf `shared/default-x-display-manager=gdm3`. Wayland 기본(`custom.conf` 그대로). gdm 자동 로그인은 끈다(냉부팅 때 5초 뒤 세션이 스스로 닫히는 gdm 버릇).
- **인사 화면 PipeWire 마스크**: `/var/lib/gdm3/.config/systemd/user/{pipewire,pipewire-pulse}.{service,socket}`, `wireplumber.service` → `/dev/null`, `chown -R gdm:gdm`. 인사 화면의 PipeWire 가 카드를 잡아 사용자 세션이 Dummy Output 이 되던 문제(lightdm 때도 같았다).
- **alsa-base 함정**: ubuntu-desktop(-minimal) 이 `alsa-base` 를 Depends 로 끌고 온다. 그 `install snd …` 줄이 이 커널에서 실패 → wcd938x 미적재 → 카드 없음. install 줄을 모두 주석(md5 `2c127a76e19f5ecc8adb8e22f0dcfa6f`) + `dpkg-divert --local --rename --divert /etc/modprobe.d/alsa-base.conf.distrib --add /etc/modprobe.d/alsa-base.conf`(우리 파일을 --rename 뒤 다시 복사) + `update-initramfs -u`.
- **인사 화면 설정 경로**: 26.04 의 gdm 50 인사 화면은 동적 사용자 `gdm-greeter`(홈은 부팅마다 지워지는 tmpfs)이고 **`/var/lib/gdm3/seat0/config`** 만 읽는다. 이미지는 `monitors.xml`(md5 `0dcce8bbac2a3f5f0d000602cc828499`, 모든 배율 1)을 `/var/lib/gdm3/.config/` 에 넣어 **첫 부팅 이전(migration)이 seat0/config 로 옮기게** 하고, 새 사용자용 사본을 `/etc/xdg/monitors.xml` 에 둔다. `/var/lib/gdm3/.config/monitors.xml` 를 설치본에 직접 두는 것은 읽히지 않았다(로그아웃 시험 125%).
- **스크롤 shim**: mutter/libinput 에 터치패드 스크롤 배율 설정이 없고 Ubuntu libinput 은 Lua 플러그인 없이 빌드됨. `/usr/local/lib/book3go/b3g-scroll.so`(소스 `.c` 옆, md5 .c `7550de89…`, .so `1266f1e4…`)가 `libinput_event_pointer_get_scroll_value{,_v120}` 을 감싸 **SCROLL_FINGER 만** 0.4 배. `LD_PRELOAD` 는 **gnome-shell 에만**:
  `/etc/systemd/user/org.gnome.Shell@.service.d/b3g-scroll.conf`(md5 `2efa89b3…`). **`@wayland` 이름은 읽히지 않는다**(세션 유닛은 `org.gnome.Shell@ubuntu.service`). 생성자가 LD_PRELOAD 를 지워 자식 앱에 안 넘어간다. 빌드 때 `LD_BIND_NOW=1 LD_PRELOAD=… gnome-shell --version` 으로 로드 확인.
- **Chrome override**: `/usr/local/share/applications/google-chrome.desktop`(md5 `cf07a4c0…`, 같은 desktop id, XDG_DATA_DIRS 에서 /usr/local 이 먼저) 의 Exec 3줄에 `--enable-features=WaylandTouchpadUnscaledScrolling`. 부드러운 스크롤 끄기는 효과 없었다.
- **BT 자동 전환**: `book3go-bt-autoswitch.lua`(md5 `2acd0915…`)는 **`/usr/share/wireplumber/scripts/`** 에, 설정 `53-book3go-bt-autoswitch.conf`(md5 `443ea706…`)는 `/etc/wireplumber/wireplumber.conf.d/`. conf 가 스크립트를 required 로 표시하므로 **둘 다 넣거나 둘 다 뺀다.**
- **입력기**: ibus-hangul, 한/영(`Hangul`) 키만 전환(Shift+Space 제거), xkb `korean:ralt_hangul`. `im-config` `run_im ibus`(`/etc/skel/.xinputrc`), fcitx5 자동 시작은 Hidden. **fcitx IM 환경 변수(GTK_IM_MODULE/QT_IM_MODULE/XMODIFIERS=fcitx)가 어디에도 없어야 한다** — `environment.d/fcitx.conf` 잔재가 GTK4 Ptyxis 의 한글을 막았다. 빌드가 이를 grep 으로 막는다.
- **dconf 시스템 DB**: `/etc/dconf/profile/user` + `/etc/dconf/db/local.d/10-book3go-gnome`(터치패드 탭·자연 스크롤·두 손가락 클릭·속도 0.0, ibus, Ptyxis 94×22 + restore-window-size false, gsd 덮개 절전) + `20-book3go-r111`(즐겨찾기: Chrome, Nautilus, Ptyxis) → `dconf update`, `/etc/dconf/db/local` 이 생겼는지 확인.
- 기본 브라우저: `/etc/xdg/mimeapps.list`(http/https/html → google-chrome.desktop, .deb → gdebi.desktop) + `update-alternatives --set x-www-browser`. GNOME/xdg-open 은 alternatives 가 아니라 mimeapps 를 본다.
- **로캘**: `LANG=ko_KR.UTF-8`(`/etc/default/locale`, autoinstall `locale: ko_KR.UTF-8` + late-command `update-locale`), `/etc/skel/.config/user-dirs.locale` = `en_US` + 영어 `user-dirs.dirs`(Desktop, Downloads…). 설치 트리 시간대 KST(`/etc/localtime` → Asia/Seoul, 9k3b).
- snapd 유닛 wants 링크 제거, firefox/snapd 핀 -1(`/etc/apt/preferences.d/no-firefox-snap-transitional` 등).
- 기본 cmdline: `/etc/default/grub.d/99-book3go-cmdline.cfg` = `GRUB_CMDLINE_LINUX_DEFAULT="console=tty0"`(quiet splash 없음, plymouth 없음). 99- 는 curtin 의 50- 뒤라 이긴다.

---

## 8. 업데이트 내성 (CH §82, R111-PLAN Addendum 8, r111-late.sh late-1…late-5)
unattended-upgrades 가 켜져 있으므로 패키지 업데이트가 고친 것을 **조용히** 되돌릴 수 있다.
1. **패키지 소유 설정 파일은 dpkg-divert**: `alsa-base.conf` → `.distrib`; 설치본에서는 `/etc/grub.d/40_custom`(→ `/usr/local/share/book3go/distrib/40_custom`, grub.d 안에 두면 update-grub 가 실행한다), `/etc/bluetooth/main.conf`, `/etc/mpv/mpv.conf` 도. 고친 패키지 파일 찾기는 `dpkg --verify`.
2. **패치 모듈은 `updates/`**(§4.4).
3. **hold**: `linux-image-<KREL>`, `linux-dtb-galaxybook3go`, `linux-firmware-galaxybook3go`. autoinstall late-command 가 설치된 linux-image 이름을 dpkg 에서 읽어 hold 한다(정확히 1개가 아니면 설치 실패).
4. **외부 커널 핀**: `/etc/apt/preferences.d/book3go-no-foreign-kernel` 이 Ubuntu linux-generic*/linux-image-[0-9]*/modules/headers/hwe/flash-kernel 을 -1 로(우분투 커널이 10_linux 기본이 되지 않게).
5. **점검기**: `/usr/local/sbin/book3go-postupdate-check`(모드 `--apt`/`--boot`/`--check`) + `/etc/apt/apt.conf.d/99book3go-postinvoke`(DPkg::Post-Invoke, `|| true` 로 apt 를 절대 실패시키지 않음) + `book3go-postupdate-check.service`(부팅 때). alsa-base install 줄 자동 재주석, 다이버전 4개, 매니페스트 md5, 모듈 해석, gdm 마스크 재생성, initramfs 훅, hold, 외부 커널, GRUB saved_entry 를 본다. 실패는 저널 + notify-send.
6. **매니페스트는 이미지 트리에서 새로 만든다**(`/usr/local/share/book3go/{manifest.md5,diversions.list}`) — 설치본의 매니페스트에는 설치본 전용 DTB 가 있다. 설치본에서 파일을 바꾸면 매니페스트 줄도 같이 고친다(CH §85: msm 줄이 낡아 부팅 점검이 한동안 실패했다).
7. 시험: `apt-get install --reinstall alsa-base` 두 번 → 우리 md5 그대로; 마스크 하나 지우기 → 자동 복구; 매니페스트 바이트 뒤집기 → rc 1. 점검기의 첫 실행에서 거짓 실패(다이버전 목록 끝 공백 기대)를 잡았다 — **점검기도 첫 실행에서 거짓 실패/거짓 통과를 확인한다.**
- 설치 후 이미지 쪽 `postupdate-check --check` 에서 허용되는 유일한 불만은 첫 부팅 전 grubenv 가 없는 `saved_entry` 다.

---

## 9. 검증 규율

### 9.1 산출물을 다시 읽는다
- 빌드 단계가 exit 0 이라는 것은 증거가 아니다. squashfs 압축은 `unsquashfs -s` 슈퍼블록, DTB 는 이미지에서 `mcopy` 로 꺼내 `dtc -I dtb -O dts`, 모듈은 `modinfo`/md5, initrd 는 `lsinitramfs`/`unmkinitramfs`, 설치 트리 패키지는 dpkg status.
- "무엇을 읽는가"와 "무엇을 지킨다고 말하는가"를 나란히 적는다. 하나의 파일을 트리·패치·출하물 중 **서로 다른 두 경로**로 검사한다(reverse-apply + MIRROR 지문).
- verify 가 녹색이어도 **독립 감사**를 한다(r92: 234개 통과 뒤 감사가 결함 9개). 결함마다 verify 에 검사 하나를 추가한다.

### 9.2 must-fail fixture
- 모든 새 검사는 **진짜 산출물 사본으로 통과(control)** 하고, **일부러 망가뜨린 입력으로 반드시 실패**해야 한다(`r28fx`: "FIXTURE DID NOT FAIL" 이면 그 검사는 발화할 수 없다는 뜻). 실패 이유를 출력해 읽는다.
- 예: udev 규칙 add-only, hwdb 105바이트 빈 파일, `/etc/.updated`, resolv.conf 에 192.168.65.7, local-kernel.list 한 줄 형식 복귀, 커널 이름 하드코딩, 실패했던 터치패드 스크립트 판.

### 9.3 pipefail 아래에서 파이프 끝에 `grep -q` 금지
- `set -o pipefail` 에서 `cmd | grep -q` 는 grep 이 일찍 닫으면 앞 명령이 SIGPIPE(141)로 죽어 **거짓 실패**한다. r111 에서 두 번(deb 목록 검사, `strings | grep -q`).
- 규칙: 먼저 변수나 파일로 받고(`out=$(cmd)`), 그다음 검사. 또는 그 스크립트를 pipefail 없이(`r111-late.sh`).
- 같은 계열: `yes '' | make olddefconfig`(141), `$(...)` 안의 diff exit 1 이 `set -e` 로 스크립트를 죽임(rebuild_image.sh, `|| true`).

### 9.4 md5 게이트는 파일과 함께 고친다
- md5 를 박아 둔 파일을 바꾸면 **같은 변경에서** 게이트(fix_rootfs*.sh 의 `put`, verify 의 기대값)를 고친다. r111 fixroot rc=1 은 monitors.xml 을 바꾸고 게이트를 안 고친 탓이었다.
- 줄바꿈이 붙은 해시와 안 붙은 해시를 비교하지 않는다(`md5sum < file | cut -c1-32`).

### 9.5 설정은 실제로 읽히는지 확인한다
- 이름을 추측한 설정 위치 셋이 안 읽혔다: `org.gnome.Shell@wayland.service.d`(→ `@.service.d`), `/var/lib/gdm3/.config`(인사 화면은 seat0/config), `/etc/wireplumber/scripts`(→ `/usr/share/wireplumber/scripts`).
- 확인 방법: `systemctl --user show <unit>` 의 DropInPaths/Environment, 프로세스의 `/proc/<pid>/maps`·`environ`, 로그아웃/재로그인 뒤 실제 동작, 재부팅 뒤 유지.
- 실행 중 바꾼 설정은 **저장되는지**까지 본다(xrandr 로 바꾼 주사율은 재부팅 뒤 사라졌다).

### 9.6 측정 시점과 같은 양
- 아무것도 안 찍은 도구는 실패가 아닌지(exit code, 타임아웃) 확인하기 전까지 측정이 아니다. 복사 중인 파일은 크기가 멈춘 뒤 해시.
- 두 수를 비교하기 전에 각각이 무엇을·어느 구간에서·어떤 단위로 재는지 한 줄로 적는다(누적 vs 증분, 압축 vs 원본, 남은 RAM vs 남은 commit, 퍼센트 vs Full 플래그).
- 이번 라운드 로그에 없다고 기능을 강등하지 않는다 — 이전 라운드에서 증명됐는지 README 부터 찾는다(예: SD 카드는 r84 에서 증명).
- 이미 확정된 항목은 매 라운드 다시 증명하지 않는다(회귀는 verify/collect 자동 줄로만).
- "직접 시험 성공"(장치에 aplay)과 "데스크톱에서 됨"(PipeWire 경로)을 구분해 보고한다.

---

## 10. 사용자의 작업 선호
- **한국어로만** 답한다. 존댓말, **"형님" 호칭 금지.**
- 브리핑은 **쉬운 말 + 표**(열 이름도 사람 말), 결론 먼저. 기술 상세·경로·로그 줄은 README 에. 이모지를 곁들인 표가 선호된다.
- **답할 때마다 푸시 알림**(PushNotification, 한 줄 한국어 요약, 해야 할 행동 먼저). 사용자는 모바일 앱으로 따라온다.
- **메인은 조율만**, 실제 작업(SSH, 체인 운전, 파일 수정, 빌드, 로그 분석)은 서브에이전트. 검증은 서브에이전트 여럿으로 병렬.
- 부팅 로그 분석: 부팅당 분석가 3명(다른 각도) + 감독 3명. **감독을 먼저 띄우고** 그 ID 를 분석가 브리핑에 넣고, 분석가 raw agent ID 목록을 감독에게 SendMessage 로 보낸다. 분석 전에 results 를 `evidence/rNNN-boot/` 로 복사.
- **설치본 작업은 포괄 승인**("전부 허용할테니 나한테 되묻지마"): 재부팅, 시험 부팅, 근거 있는 핀 시험, 드라이버·모듈 빌드·설치, 패키지 설치는 묻지 않고 하고 결과만 보고. 묻는 것은 사람만 할 수 있는 관찰뿐. 안전선(§11)은 그대로. 기본 부팅 변경은 확인 뒤.
- 권한 분류기가 막으면 우회하지 않고 막힌 명령을 사용자에게 알린다. 전달된(relayed) 승인으로 설정을 바꾸지 않는다(T7).
- **USB 기록은 사용자 몫(Rufus).** 설치기 실행도 사용자 몫.
- 사람의 물리 행동이 측정 대상일 때만 별도 손 스크립트를 만든다. 나머지는 수집기 한 섹션.
- 성공이 확정된 기능은 다음 이미지의 기본(0번/기본 항목)에 합친다.
- 이미지를 만들지 말라고 하면 분석 + 계획까지만, 빌드 파일도 건드리지 않는다.
- 브라우저는 사용자가 관리한다(설치 후 사용자가 ollama, enhanced-h264ify 를 다시 깔고 Wi-Fi 를 다시 잇는다).

---

## 11. NEVER DO (엄격한 목록)

**되돌릴 수 없는 것 — 기기와 데이터**
1. `modemst1` / `modemst2` / `fsg` / `fsc` 에 쓰지 않는다. IMEI 를 출력하거나 기록하지 않는다. EFS 를 지우면 IMEI 가 복구 불가로 날아간다.
2. 디스크를 `sda…` 글자로 고르지 않는다(부팅마다 바뀐다). 내장 디스크·블록 장치에 쓰지 않는다. **설치기에서 12 MiB EFS 디스크를 고르지 않는다**(111 GiB 디스크).
3. 허락 없는 모뎀 쓰기 명령(`qmicli … set` 등)을 보내지 않는다.
4. `/sys/kernel/debug/clk/clk_summary` 를 읽지 않는다(CPU 하드락, `timeout` 으로 구제 안 됨). 전체 레지스터 덤프 금지 — WCD938x/SoundWire, PMIC 포함. 허용 상한은 **읽기 전용·대상 한정 읽기, 그것도 승인 뒤**.
5. `/sys/kernel/debug` 를 `grep -r` 하거나 `*` 로 통째 읽지 않는다(`find -name` 사용). **DP-1 debugfs `dp_test_*` 를 읽지 않는다**(커널 oops).
6. `i2c-0` / `i2c-10` 에 강제 I2C 접근을 하지 않는다(컨트롤러 멈춤·패닉). BQ25710/게이지가 i2c-10 에 있다 — 충전 칩은 커널 드라이버·게이지 요청값 범위에서만.
7. 배터리 충전 전압·전류를 게이지 요청값보다 높이지 않는다. 45 °C 를 넘으면 중단.
8. 믹서 **값 읽기**를 하지 않는다(쓰기만 허용된 시기가 있었다, verify-live 규칙).
9. GPU 상한 550 MHz 를 올리지 않는다.

**비밀**
10. `acpi-MSDM.bin`, `bt-25-dpp-struct.txt` 를 열거나 복사·커밋하지 않는다(Windows OEM 키 평문).
11. 비밀번호를 echo·명령줄·파일·로그·overlay·README 에 쓰지 않는다. `sudo -S` 헤어스트링과 파일 heredoc 을 섞지 않는다(CH §73 사고). 사고가 나면 파일 교체 + 저장소 검사 + 비밀번호 변경 권고.
12. Wi-Fi 자격 증명을 빌드·overlay·저장소에 넣지 않는다.
13. **비공개 펌웨어를 공개·배포하지 않는다**: `firmware-extra/modem_pr/`, `firmware-extra/kodiak/qdsp6m.qdb`(삼성/퀄컴 driver_export 유래), `/root/private-capture-20260927`. 저장소를 공개할 일이 생기면 반드시 제외.

**시험 방식**
14. DP 시험 중 `s2mm006` 을 hot-reload(rmmod/insmod) 하지 않는다 — HPD 브리지가 바뀌어 결과가 무효. 모듈 교체는 재부팅으로만.
15. 커널 계획 없이 xrandr/DP 실험을 하지 않는다. **`xrandr --output eDP-1 --off` 처럼 패널을 끄지 않는다**(복구 불가, 재부팅 필요).
16. 오디오 토폴로지를 실시간으로 바꾸지 않는다(`book3go-audio-reload`: 카드 해제 순간 APM -110, 재부팅까지 소리 없음). 토폴로지는 부팅 인자 `firmware_class.path` 로만.
17. 시험을 위해 `saved_entry`(기본 부팅)를 바꾸지 않는다 — **1회 `grub-reboot` 만.** 기본 변경은 사용자 확인 뒤.
18. 옛 DTB 위에 시험 DTB 를 만들지 않는다 — 현재 기본 DTB 위에.
19. 재부팅을 알리지 않고 하지 않는다. 노트북을 두 에이전트가 동시에 조작하지 않는다.
20. 시험 중 3.3 GB 노트북에서 큰 파일 `strings` 같은 무거운 읽기를 하지 않는다(멈춤·재시작, 분석은 컨테이너에서).
21. WirePlumber HDMI nosuspend 같은 "겉모습" 수정으로 진짜 멈춤을 만들지 않는다(CH §74, 되돌림).
22. UCM 에 하드웨어가 없을 수 있는 장치를 무조건 선언하지 않는다(ControlExists 조건).

**데스크톱**
23. `/etc/dconf/profile/gdm` 과 scaling-factor 키 파일(`local.d/11-book3go-scale`, `gdm.d/10-book3go-scale`)을 넣지 않는다 — 인사 화면이 깨졌다(r111-late.sh late-6 이 막는다).
24. WirePlumber 스크립트를 `/etc/wireplumber/scripts` 에 두지 않는다(검색 경로 아님 → required 컴포넌트 실패 → ~10초 Dummy Output).
25. GNOME/ibus 이미지에 fcitx IM 환경 파일(`environment.d/fcitx.conf`, GTK_IM_MODULE=fcitx 등)이나 fcitx5 를 넣지 않는다.
26. 패키지 소유 파일을 dpkg-divert 없이 고치지 않는다. 패치 모듈을 `kernel/` 에만 두지 않는다(updates/).
27. 우리 커널 initramfs 를 건드리는 패키지(plymouth 를 끄는 xubuntu-artwork 등)를 넣지 않는다. initramfs 를 다시 만들면 remoteproc 4개를 확인한다.
28. 증상을 숨기지 않는다(중복 아이콘을 숨김 설정으로 가리기 등) — 원인(시작 순서)을 고친다.

**빌드**
29. icecc 가 가능할 때 커널을 로컬만으로 빌드하지 않는다. 한 트리에서 CC 를 plain ↔ icecc 로 바꾸지 않는다. Kconfig 를 icecc 로 돌리지 않는다.
30. pipefail 아래에서 파이프 끝에 `grep -q` 를 쓰지 않는다 — 먼저 받고 검사.
31. md5 를 박은 파일을 바꾸고 게이트를 그대로 두지 않는다.
32. hwdb 를 빌드 chroot 에서 컴파일하지 않는다(105바이트 빈 hwdb.bin).
33. `fix_rootfs.sh` 를 인자 없이 부르지 않는다. 빌드 순서에서 단계를 빼지 않는다(r98 은 install_kernel.sh 를 빼 낡은 vmlinuz 를 실었다). .dts 를 바꾸고 DTB 재생성 전에 step7 을 돌리지 않는다.
34. 빌드 DNS(192.168.65.x)를 트리에 남기지 않는다. 한 저장소를 두 번 정의하지 않는다(autoinstall 에 `sources:` 스탠자 금지 — r105 설치 실패).
35. 0013 패치를 넣지 않는다.
36. 빌드 도중 컨테이너 `/root/port` 의 입력 파일을 바꾸지 않는다(감시자가 md5 불변을 본다) — 늦은 수정은 late 단계로.
37. 사용자 승인 없이 이미지를 빌드하지 않는다. 옛 이미지를 보관하지 않는다. USB 기록 스크립트를 만들지 않는다. 설치기를 대신 실행하지 않는다.
38. 산출물을 다시 읽지 않고 "반영됨"이라고 보고하지 않는다.
39. `rm` 에 glob 을 쓰지 않는다(이 기계엔 `trash` 가 없다 — 지우기 전에 `ls -la` 로 보고, 재생성 불가한 것은 묻는다).

---

## 12. 열린 항목과 다음 라운드

### 12.1 r111 에서 확인할 것 (설치 후)
- 설치 경로: I2(udev `ACTION!="remove"`), I3(rsync) 확인, 111 GiB 디스크, curtin 디스크 가드 동작.
- 첫 부팅: `systemctl status book3go-kbd-retrigger`, `systemd-hwdb query evdev:input:b0018v0CF2p9028e0100` → `KEYBOARD_KEY_70073=f21`, `/etc/udev/hwdb.bin` 크기.
- venus 5/5, 모뎀 대역, EFS 불변, 로그인 화면 100%, 스크롤, BT 전환, 충전 LED 색(배터리 90% 아래에서 빨강→초록), 왼쪽 충전 → 뽑기 → 오른쪽 충전 순서에서 "forced C path off" 로그.
- `verify.sh:1395` 덮개 검사 갱신 여부.

### 12.2 r112 — GUI 설치기 (R111-PLAN "Next round (r112)")
- 사용자 요청(2026-09-27 ~18:00): 다음 이미지부터 **그래픽 Ubuntu Desktop 설치기**(desktop-provision/desktop-bootstrap Flutter snap, 같은 subiquity/curtin 백엔드).
- r111 판정: NO-GO(라이브 트리에 gdm3/gnome-shell/snapd 없음, subiquity 26.04.1 은 snap 을 풀어 둔 디렉터리, pkgplan 에 설치기 deb 없음, EFS 가드 재배선 위험).
- 계획(19:10, "r111 끝나면 바로 시작"): **r111 스냅숏에서 증분 빌드** — kernel/deb/extmod/step7/설치 트리 건너뜀; 라이브에 GNOME + gdm 자동 로그인 + 설치기 snap + 가드 재배선; TUI 설치기는 예비 부팅 항목으로 유지; 전체 verify + 감사.
- 단계: ① arm64 snap 을 온라인에서 한 번 받아 md5 를 `evidence/r112/` 에 ② seed 방식 vs 풀어 두기 결정 ③ 라이브 GNOME 세션 ④ 설치기의 subiquity 서버가 우리 autoinstall.yaml 을 읽는지 확인 ⑤ 설치기 snap 안의 curtin 에 `patch_curtin_disk_guard.py` 재적용 + fix_rootfs.sh 게이트 ⑥ `book3go-protect-luns` 를 설치기 서버보다 먼저(Before=) ⑦ 이미지에서 다시 읽는 게이트(gdm 자동 로그인 파일, snap 파일, 패치된 block_meta.py, LUN 가드 순서).
- 반드시 가져갈 것: curtin 디스크 가드(애매한 디스크 거부, `_LUN[0-9]+` 시리얼), protect-luns, udev 수정, multipath purge, rsync, autoinstall(grub-set-default book3go-chgled, preserve_sources_list, hold, late-commands), Chrome/GNOME/dconf/업데이트 내성 묶음.
- r111 이 s2mm006 v2.6 이나 스크롤 shim 을 빠뜨렸다면 r112 에서 넣는다.

### 12.3 열린 목록 (I2I §5–§6, LES §11)
| 항목 | 상태 |
|---|---|
| 3마이크 배열 (I-MIC3) | WCD938x SoundWire 캡처 안 됨. tx-port-mapping `<1 2 3 3>` 로 "All ports busy" 는 피함, "Digital Mic1-8" 위젯으로 스트림은 돎, 신호 없음. 다음 후보 MIC BIAS 1.8 V 경로. 레지스터는 읽기 전용만 승인 |
| 외부(아날로그) 마이크 | WCD 아날로그 경로, 미착수 |
| 대기 전력 | powertop 측정 대기, noclkig 1회 시험 미실행 |
| GPU 부팅 오류 | 8번 중 1번(첫 명령 전 CP 멈춤), devcoredump 5분 안 수집 |
| 부팅 때 모니터 감지 | 한 번 미감지(hpd 재전송 없음). 재발 시에만 s2mm006 HPD 재조회 |
| 삼성 EC 기능 (I-SEC) | 충전 상한·감시 타이머, EC2(i2c14 0x62) 핫키, 그립 A96T396 — notes/samsung-ec-drivers.md |
| 헬퍼 유닛 (I29) | gpu-gov, iris-pm, rtc-wake 를 아무도 안 부름. iris-pm 은 삭제 후보 |
| 모뎀 데이터 | 사용자 결정으로 범위 밖(SIM 없음) |
| verify.sh:1395 | 덮개 ignore 기대 → suspend 로 갱신 |

---

## 부록 A. 처음 한 시간 체크리스트
1. 이 문서, `docs/INSTALLED-TO-IMAGE.md`, README 마지막 10개 절, `R111-PLAN.md` 머리, `evidence/r111/STATUS.txt` 를 읽는다.
2. 사용자에게 한국어로 현재 상태를 표로 보고하고 푸시 알림.
3. 컨테이너가 살아 있는지, Windows commit 여유, 우분투 PC `<ICECC_SCHEDULER>:8765` 도달, 노트북 `<LAPTOP_IP>` SSH 도달을 **읽기 전용으로** 확인(서브에이전트).
4. 설치본의 `grub-editenv list`(saved_entry), `uname -r`, `/proc/device-tree/book3go,dtb-name`, remoteproc 4개, `aplay -l`, EFS md5 4개를 기준선으로 기록.
5. 그다음부터 §6 루프.

## 부록 B. 주요 파일 지도
| 파일 | 역할 |
|---|---|
| `r111build.sh` | 빌드 운전(단계, 재개, STATUS) |
| `build_kernel_icecc.sh`, `build_deb_icecc.sh` | icecc 커널·deb |
| `install_kernel.sh`, `step7.sh` | 커널을 두 트리·저장소에, 설치 커널 = 라이브 커널 |
| `fix_rootfs.sh` (+ `fix_rootfs_r111.sh`) | 두 트리 가공(섹션 9x, 9w2, 9k2b… r111-a…h) |
| `r111-late.sh` | 늦은 단계(업데이트 내성, 0016, v2.6, GNOME 후속) |
| `rebuild_image.sh` | DTB 전부 컴파일, squashfs, 이미지 |
| `verify.sh` (+ `verify_r111.sh` 섹션 28) | 산출물 검사 + fixture |
| `autoinstall.yaml` | 설치 대화 항목, 로캘, late-commands(dtb, hold, update-grub, set-default, locale, 그룹) |
| `patch_curtin_disk_guard.py` | curtin 이 애매한 시리얼 디스크를 거부하게 |
| `grub-42_book3go` | 설치본 GRUB 항목 생성기(update-grub 시점에 커널·root 를 읽고 DTB 는 `search --file`) |
| `kernel-modules/` | hid-book3go-kbd, s2mm006 |
| `patches/` | 커널 패치 |
| `installed-overlay/` | 설치본 파일 사본 + CHANGES.md |
| `notes/` | 블록별 분석(typec, speaker, hdmi, charge-led, power, graphics, host-ops, lessons) |
| `evidence/` | 1차 측정 원본(결론 아님) |
