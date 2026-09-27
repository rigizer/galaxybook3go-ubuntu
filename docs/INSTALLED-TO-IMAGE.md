# 설치본 → 다음 이미지 반영 문서 (INSTALLED-TO-IMAGE)

작성 2026-09-27. 설치본(내장 UFS, r110에서 설치)에서 해결한 것을 다음 이미지(r111)에 넣기 위한 단일 목록이다.
사용자 지시 (2026-09-27, 원문): **"지금까지 해결해둔거 이미지에 반영해둘 수 있도록 문서에 기록해놔. 그리고 향후에도 이 정책 유지해"**

출처: `installed-overlay/CHANGES.md`(이하 CH §n), `notes/installed-trial-log.md`(T n), `R111-PLAN.md`(추가 절 포함),
`R110-PLAN.md`, `notes/modem-5g-analysis.md`, `notes/driver-export-findings.md`, `notes/speaker-amp-r110.md`,
`notes/remaining-drivers-plan.md`, README §3.121-3.123. 줄 번호는 이 문서 작성 시점의 소스 기준이다(소스를 고치면 다시 확인).
**CH 번호 중복 주의:** CHANGES.md 는 §16·18·19·21·33·41 이 두(§21은 세) 절이다(재번호 안 함 — 참조가 많음). 여기서 CH §21 = 키보드(I9)·오디오 시험 도구(X9), §33 = Fn 키(패널 수리는 X8), §41 = apt(I18-I20)·스피커 MI2S2(§3 표), §18 = 그룹, §19 = htop 또는 Lubuntu(X1). "(result)"·"(update)" 절은 같은 번호의 후속이다.

---

## 1. 개요

2026-09-26부터 **설치본이 작업 기반**이다. 라이브 USB는 설치 매체이고, 새 수정은 설치본에서 먼저 확인한 뒤 소스로 옮긴다.
설치본 기본 부팅 항목: ~~`book3go-full`~~ → ~~`book3go-chgled-nodp`(13:53~15:05)~~ → **현재(2026-09-27 15:05~) `book3go-chgled`** (DP 소리 + 0014 v3 + 0015 + 0015b; 예비 `book3go-chgled-nodp`) (§6). 0번 항목은 복구용.

> **주의 (2026-09-27 15:00 동기화):** 아래 두 표("지금 되는 것"/"안 되는 것")는 2026-09-27 오전 기준이며 일부 낡았다.
> 현재: 스피커·내장 마이크 1개 동작(I24b), 충전 LED 동작(I-LED), HDMI 화면 동작 144 Hz(I-TYPEC/I-HDMI), 덮개 절전 동작(I-PWR),
> 3마이크 배열은 마이크 1개로 결론(I-MIC3), HDMI 소리는 0015/0015b 로 해결, 기본 켜짐(I-HDMIAUD, 15:05). 정본은 §2 표와 §6.

### 지금 되는 것 (설치본)

| 영역 | 상태 | 근거 |
|---|---|---|
| 부팅·GRUB | book3go-full 기본, grub-reboot 1회 항목(modem, mic, spk, spk2) 동작 | CH §6, 7, 14-16 |
| 모뎀 켜기·안전 | running, rmtfs `-r`, EFS md5 4개 불변, guard 감시 OK | CH §8, 15 |
| 모뎀 전파 대역 | RF 파일 반입 후 LTE/5G NR(n77/78) 대역 인식 (SIM 없음 → 통신은 미시험) | CH §40, T26 |
| 소리 카드 | 카드 생성, 재생 스트림 진행 (스피커 소리는 안 들림 — 아래) | CH §15 |
| RTC 깨우기 | rtcwake 30초 뒤 스스로 깨어남 (s2idle) | CH §15 |
| 수동 절전 | book3go-suspend, 전원 버튼 깨우기 | CH §15 |
| GPU | glmark2-es2-drm 동작 (점수 486-703 편차, CH §30) | CH §17 |
| 영상 디코더 | venus로 교체 후 5/5 (iris는 1/5) | CH §36 |
| 카메라(USB UVC) | 1280x720 MJPG 30fps | CH §17 |
| 블루투스 | 컨트롤러 동작, 주소 정상 (페어링 미시험) | CH §12 |
| 유선랜·apt | resolv.conf 수정 후 DNS·시계 동기화·apt update 성공 | CH §41 |
| 키보드(GUI) | tablet 태그 제거 규칙 후 동작 | CH §21 |
| Fn 키 | 밝기·음량·디스플레이 동작, 터치패드(Fn+F5)는 소프트웨어 경로 확인 | CH §33, 33b, 34 |
| 데스크톱 | Xfce + LightDM (설치본 전용), 한글 입력 fcitx5, Falkon | CH §45, 31, 43 |
| 시간대 | KST | CH §42 |

### 안 되는 것 / 미확정

| 영역 | 상태 | 근거 |
|---|---|---|
| 스피커 | MI2S1·MI2S2 둘 다 DSP 오류 없이 재생·gpio63 켜짐·비트클럭 1.536MHz 확인, **그러나 들리지 않음** | CH §38, 41, 41b |
| 내장 마이크 | 4개 모두 정확히 0. 마이크 바이어스 가설 반증, 작업 중단(중단 조건 M) | CH §23 결과, T16 |
| 충전 | 왼쪽 포트 충전기 online=0, LED 꺼짐. pmic_glink 가설 반증, 사용자 쪽 확인 대기 | CH §46, T28 |
| 모뎀 통신 | 대역은 잡히나 SIM 없음 → online/데이터 미시험 | CH §40 |
| Fn+F5 실키 | 소프트웨어 단계는 모두 정상, 실제 키가 X까지 오는지만 미확인 | CH §33b, T19b |
| Fn F1 등 | 일부 키는 어떤 입력 노드에도 이벤트 없음 | CH §33 |
| Wi-Fi 접속 | 사용자 결정으로 생략(유선랜만) | CH §11 |
| 지문 | 장치 없음 | CH §17 |

---

## 2. 수정 목록 (한 줄 = 한 수정)

이미지 반영 상태 값: **소스에 반영됨 / 커널 재빌드 필요 / 파일 반입 필요 / 설치본 전용(이미지 제외) / 미해결**
("소스에 반영됨"은 빌드 전 — 실제 이미지에서 확인은 r111 빌드 뒤 verify와 실기로.)

### 2.1 이미지 대상

> 2026-09-27 r111 빌드 뒤: I1–I22, I25, I32 ("소스에 반영됨")도 이제 in image r111 (ce4faa82) — verify 0 실패, 감사 통과(evidence/r111/).

| # | 증상 | 원인 | 최종 수정 (파일·명령) | 설치본 적용 | 이미지 반영 상태 | 반영 위치 | 남은 일 |
|---|---|---|---|---|---|---|---|
| I1 | 설치 1차 실패 (r109): clear-holders `multipath -r` exit 1 | multipath-tools 있음 + 커널 DM_MULTIPATH 없음 | 두 트리에서 multipath-tools purge(kpartx 유지), multipathd mask | (설치 전 단계) T1 | 소스에 반영됨 (r110) | fix_rootfs.sh 8a3b :528-551 | 없음 |
| I2 | 설치 2차 실패 (r110): 디스크 가드 0개 | 59-book3go-serial-lun.rules가 `ACTION=="add"`만 → wipefs change 이벤트 후 LUN0 이름표 사라짐 | `ACTION!="remove"` (두 트리 + initramfs 훅 사본) | 라이브에서 손 수정 후 설치 통과, T2 | 소스에 반영됨 | fix_rootfs.sh 9x :2207-2243; verify 27a; fixtures/r111-udev-change.sh | r111 설치로 확인 |
| I3 | 설치 3차 실패 (r110): curtin extract 실패 | 라이브에 rsync 없음 | `provision_packages "$LIVE" ... rsync` | 라이브에 deb 손 설치, T3 | 소스에 반영됨 | fix_rootfs.sh :2345; verify 27b | r111 설치로 확인 |
| I4 | 설치본에 모뎀 스크립트·유닛 없음 | 9g0b·M0-3 블록이 `$LIVE`만 기록 | book3go-modem, 3 유닛(rmtfs-ro/modem/guard, `book3go.modem=on` 게이트), wants 링크, book3go-suspend를 $INST에 같은 바이트로 복사 | CH §1-4 | 소스에 반영됨 | fix_rootfs.sh 9g0b 끝 :1619-1636, suspend :2892-2895; verify 27c | 없음 |
| I5 | grub-reboot 1회 항목이 안 먹음 | 기본값이 0 고정 | `/etc/default/grub.d/10-book3go.cfg`에 `GRUB_DEFAULT=saved` (md5 bc69a5f7…) | CH §7 | 소스에 반영됨 | fix_rootfs.sh 9v :1982-2030 (≈:2017); verify 27d | 없음 |
| I6 | 설치본에 모뎀/전체 기능 부팅 항목 없음 | 설치본 GRUB는 기본 항목만 | 생성기 `grub-42_book3go` → `$INST/etc/grub.d/42_book3go` (book3go-modem, book3go-full; 커널·root는 update-grub 시점에 읽음, `search --file`로 DTB) | CH §6, 14 (설치본은 정적 40_custom + 42_book3go) | 소스에 반영됨 | fix_rootfs.sh 9v2 :2031-2043; verify 27d | 없음 |
| I7 | 기본 부팅이 소리·RTC 없는 항목 | 기본 항목이 0번 | late-command `grub-set-default book3go-full` (update-grub 뒤) | CH §16 (사용자 승인) | 소스에 반영됨 | autoinstall.yaml :94, :100; verify 27h | 없음 |
| I8 | 소리+모뎀+RTC 알람을 모두 가진 DTB 없음 | 기본 DTB는 sound disabled + `qcom,no-alarm` | 새 DTS `sc7280-samsung-galaxybook3go-modem-audio-rtc.dts` (modem-audio − no-alarm); dtb deb 2.1에 modem·modem-audio-rtc 포함 | CH §5, 13 (fdtput판, dtc 차이 0줄) | 소스에 반영됨 | rebuild_image.sh :49-127; step7.sh :80-123, :134, :139; verify 27e, 27f, 26f | 없음 |
| I9 | GUI에서 내장 키보드 안 됨 | 0cf2:9028이 tablet pad로 태그, libinput은 부모 inputN 태그를 봄 | `61-book3go-keyboard.rules`, `KERNEL=="input*\|event*"`, ID_INPUT_TABLET/_PAD 제거 (md5 cf2c23ec…) | CH §21 | 소스에 반영됨 | fix_rootfs.sh 9w2 :2046-2068 (두 트리); verify 27g | 없음 |
| I10 | Fn+F5(터치패드) 단축키로 못 잡음 | 노트북이 Ctrl+Win+F24(스캔 70073)를 보내고 F24는 X 키 이름 없음 | hwdb `61-book3go-keyboard.hwdb` F24→F21(XF86TouchpadToggle), 빌드 중 hwdb 컴파일 금지(qemu에서 빈 hwdb.bin) → 부팅 때 systemd-hwdb-update | CH §33 | 소스에 반영됨 | fix_rootfs.sh 9w2 :2082-2149; verify 27k | 실키 확인(CH §33b) |
| I11 | 터치패드 켜고 끄기 스크립트 | 첫 판은 꺼진 장치(“∼” 표시)를 다시 못 켬 | `/usr/local/bin/book3go-touchpad-toggle` (logger 기록 포함, md5 5eba71ca…); 패키지 xinput, libnotify-bin | CH §33, 33b | 소스에 반영됨 | fix_rootfs.sh 9w2 heredoc TPSH, :2356 패키지; verify 27k, 27i | 데스크톱 단축키 연결은 데스크톱별(설치본 전용) |
| I12 | 첫 부팅 경쟁: hwdb 컴파일 전에 키보드가 처리됨 | udev 처리 순서 | `book3go-kbd-retrigger.service` (hwdb-update·udev-trigger 뒤, DM 앞, inputN·eventN 두 번 trigger) | 설치본은 이미 컴파일됨(해당 없음) | 소스에 반영됨 | fix_rootfs.sh :2150-2175; verify 27k (r11_retrig) | 첫 부팅에서 `systemctl status` 확인 |
| I13 | Fn 밝기키: 도우미 없이 쓰기 불가 | brightness가 root 전용 | `62-book3go-backlight.rules` chgrp video + chmod g+w (md5 4d3bd490…) | CH §34 | 소스에 반영됨 ($INST만) | fix_rootfs.sh 9w2 :2069-2081; verify 27l | 없음 |
| I14 | 일반 사용자에게 사운드카드 안 보임 | 사용자가 audio 그룹 아님 | late-command: sudo 그룹 사용자 전원 `usermod -aG audio,video,render` | CH §18, T9 | 소스에 반영됨 | autoinstall.yaml :104; verify 27h | 없음 |
| I15 | 기본 도구 없음 | 서버 설치(316 패키지) | `provision_packages "$INST" ... htop net-tools btop locales xdg-utils pkexec xinput libnotify-bin` | CH §19, 32, 33 | 소스에 반영됨 | fix_rootfs.sh :2356; verify 27i | 없음 |
| I16 | Qt 앱이 C 로캘로 떨어짐 | 로캘 C/C.utf8/POSIX 뿐 | en_US.UTF-8, ko_KR.UTF-8 locale-gen (LANG은 설치 화면에 맡김) | CH §32 | 소스에 반영됨 | fix_rootfs.sh :2358-2375; verify 27j | 없음 |
| I17 | 밝기 도우미 실패 ".xsession-errors: pkexec: not found" | pkexec 미설치 | pkexec 설치 (I15에 포함) | CH §32, 34, T19 | 소스에 반영됨 | fix_rootfs.sh :2356; verify 27i | 없음 |
| I18 | apt update 무한 대기 | 설치 트리 resolv.conf가 빌드 도커 DNS `192.168.65.7` 고정 (provision_packages가 복원 안 함) | chroot_dns_on/off, 11b에서 두 트리 모두 stub 심볼릭 링크 강제; stage2·install_cloudinit에서도 복원 | CH §41, 44, T27 | 소스에 반영됨 | fix_rootfs.sh :2294-2295, :2315, :2326, 11b :2563; build_rootfs_2604_stage2.sh :28, :40; install_cloudinit.sh :31, :35; verify 23h | 없음; r112: in the image (Docker DNS backup etc/.resolv.conf.systemd-resolved.bak removed from both trees, verify 29) |
| I19 | apt 소스가 한 줄 형식 + 로컬 저장소 Translation 경고 | 옛 sources.list | 11a: ubuntu.sources + local-kernel.sources(Trusted: yes, Languages: none), local-kernel.list 삭제 | CH §44 (설치본은 apt modernize-sources 결과) | 소스에 반영됨 | fix_rootfs.sh 11a :2500-2560, :2680; verify 23h | 없음 |
| I20 | apt upgrade가 우리 커널·DTB를 바꿀 위험 | hold 없음 | late-command: 설치된 linux-image-* 1개 + linux-dtb-galaxybook3go `apt-mark hold` | CH §41 | 소스에 반영됨 | autoinstall.yaml :89; verify 23h (r11_hold) | 없음 |
| I21 | 모뎀 전파 대역 none / offline | 모뎀이 TFTP로 요청하는 RF 파일(`modem_pr/so/544_3_0.mbn` 등) 없음 | driver_export에서 `modem_pr/`(151개: so/544_{0..3}_0.mbn, mcfg_hw, mcfg_sw) + `kodiak/qdsp6m.qdb` → `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/` | CH §40, T22, T26 | 소스에 반영됨 | fix_rootfs.sh 9k2b :763-797 (MANIFEST.md5 대조 후 두 트리에 복사, MANIFEST는 안 실음); verify 27m r11_modemrf (544_3_0.mbn cc17c568…, qdsp6m.qdb 147ee24f…, 151개) | **비공개**: 삼성/퀄컴 드라이버 파일. 공개 저장소·배포 금지. 저장소는 git이 아니어서 .gitignore 없음 — 공개할 일이 생기면 `firmware-extra/modem_pr/`, `firmware-extra/kodiak/`를 반드시 제외 |
| I22 | tqftpserv 요청 로그가 저널에 안 보임 | stdout 버퍼링 | drop-in `tqftpserv.service.d/linebuf.conf`: `ExecStart=/usr/bin/stdbuf -oL /usr/bin/tqftpserv` | CH §27d | 소스에 반영됨 | fix_rootfs.sh 9k2c :798-823 (두 트리, stdbuf·libstdbuf.so 없으면 빌드 실패); verify 27m r11_linebuf | 26.04의 stdbuf는 uutils(`/usr/libexec/rust-coreutils/libstdbuf.so` 사용), chroot에서 -oL 동작 확인 |
| I23 | 영상 디코더(iris) 1~2회 뒤 멈춤 | iris gen1이 sc7280에서 stream-off FLUSH에 펌웨어 무응답 → 이후 전부 무응답 (펌웨어 한계 아님) | `CONFIG_VIDEO_QCOM_IRIS=n`, `CONFIG_VIDEO_QCOM_VENUS=m` 유지 → venus가 sc7280을 맡음. 70-book3go-v4l2.rules에 `qcom-venus-decoder*/encoder*` 줄 | CH §29B, 36 (설치본은 재빌드 venus 모듈 + iris 블랙리스트) | in image r111 (ce4faa82) | fix_rootfs.sh 9k3 :842, :844 (venus 줄), :851-872 (book3go-video.conf); verify 27m r11_venus; 커널 .config | 규칙 파일 md5 f0f016cd… = venus-inst.sh 결과. book3go-iris-pm·29A 우회는 불필요해짐. test-gpu-video.sh 이름 확인 |
| I24 | 스피커: DSP가 I2S 설정 거부(1001006) | ① 토폴로지 인터페이스 종류가 SDR(LEMANS에서 복사) — sc7280은 LPAIF ② 기계 드라이버가 qcs6490에서 MI2S 비트클럭을 안 켬 ③ DT에 bclk 클럭 없음 | ① `topology-src/B3G-SPK.m4` SDR→LPAIF (tplg md5 73f08983…) ② `patches/0009-book3go-sc7280-mi2s-bclk.patch` (`.mi2s_bclk_enable = true`) ③ spk/spk2-overlay.dtsi에 `&q6apmbedai` dai@12/@14 bclk | CH §25, 37, 38, 41 | **커널 재빌드 필요** (0009) + tplg/DT 파일 반입 | 커널 patches/; rebuild_image.sh DTB 목록에 spk/spk2 추가 여부; `/usr/lib/firmware/book3go-spk/` 반입 | **미해결: 소리가 들리지 않음**(MI2S1·MI2S2 모두). 0번 기본에 합치지 않음 — 시험 항목으로만. **(2026-09-27 대체: I24b 에서 해결 — 변형 D/E VA/PRIMARY/SD1, 0009 만 사용)** |
| I25 | 시간이 UTC | 설치본 기본값 UTC | 설치 트리 `/etc/localtime` → Asia/Seoul, `/etc/timezone` | CH §42 | 소스에 반영됨 | fix_rootfs.sh 9k3b :873-892 ($INST만); verify 27m r11_tz | autoinstall `timezone:`은 서버판에 화면이 없고(데스크톱판만 대화형) 결과가 cloud-config로만 가는데 설치 트리에 cloud-init이 없어 적용 안 됨; in-target timedatectl은 chroot에서 불가. 그래서 트리에 직접 설정. 사용자 선택을 덮어쓰는 화면 없음 |
| I26 | 키 입력 주입 시험 불가 (/dev/uinput 없음) | CONFIG_INPUT_UINPUT 꺼짐 | `CONFIG_INPUT_UINPUT=m` 제안 | 적용 안 함 (커널) | in image r111 (ce4faa82) | 커널 .config | 사람 없이 Fn+F5 경로 시험용 |
| I27 | 마이크 0 (VA-DMIC) | 미상. 바이어스 가설 반증 | 없음 (-mic DTB는 이미지 제외) | CH §22, 23 결과 | **미해결 → 2026-09-27 I24b 로 해결(DMIC4/5, LPI 12/13, 물리 마이크 1개). 3마이크 배열은 I-MIC3** | — | 작업 중단(중단 조건 M). 토폴로지 교체는 실시간 재로드 금지, 부팅 인자로만 |
| I28 | 충전기 인식 안 됨(왼쪽 포트) | 미상. PD는 외부 I2C 칩 + EC 담당, pmic_glink는 펌웨어가 꺼 둠 | 없음 | CH §46 | in image r111 (ce4faa82) | — | 사용자: 오른쪽 포트, 다른 충전기, 꽂은 채 완전 종료 후 켜기 2026-09-27 갱신: 유력 원인은 뽑을 때 BQ25710 ChargeCurrent가 0으로 리셋되는 것뿐(왼쪽 전원 경로는 켜진 채 유지) → I-TYPEC(s2mm006 v2 충전 전류 재무장)에서 처리, 시험 결과 대기 |
| I29 | 헬퍼(gpu-gov, iris-pm, rtc-wake)가 설치본에 있으나 아무도 부르지 않음 | 유닛·규칙 없음 | 없음 (결정 필요) | CH §17 | **미해결** | — | iris-pm은 I23 후 삭제 후보 |
| I30 | HDMI 외장 모니터 인식 안 됨 | 외장 출력은 USB-C DP 대체 모드뿐, 연결 신호(HPD)는 EC만 제공(gpio47은 다른 장치 몫) | 없음 (시험 DTB 안 만듦) | CH §47 | in image r111 (ce4faa82) | — | EC USB-C 상태 드라이버 필요. 그 뒤 DT: mdss_dp + qmpphy 연결 |
| I30b | (계속) 오른쪽 USB-C DP | PD 칩 = 삼성 S2MM006 + DP 전환 칩 Parade PS8743B, 윈도 EmuEC 드라이버가 직접 대체 모드를 켜고 전환 칩을 설정. 0x76 UCSI 는 윈도에서도 꺼짐(_STA=0). 리눅스 드라이버 없음 | 없음 (시험 DTB·재부팅 안 함) | CH §49 | **해결 (2026-10-26 정리)**: s2mm006 dp=1 + msm 패치(0020/0021)로 오른쪽 USB-C DP 144Hz, README §3.167/§3.173 | FOR THE IMAGE: 새 커널 드라이버(S2MM006+PS8743B) + DT | 드라이버 개발은 I2C 쓰기가 필요 → 사용자 승인 후. I28 단서: 충전 경로 스위치도 EmuEC가 GPIO로 켬 |
| I24b | 스피커+마이크 (윈도 경로: LPI I2S1, DSP 포트 QUINARY_MI2S_RX, 토폴로지 LPAIF VA/PRIMARY/SD1; 앰프 gpio81; 마이크 LPI 12/13 = VA DMIC4/5) | 변형 A/B/C(LPAIF/QUINARY)는 DSP 거부 1001006; 윈도 ACDB 해독으로 VA/PRIMARY/SD1 확인 | DT: spk3-overlay.dtsi + LPI 8 (…-typec-spk3b.dts); tplg: topology-src/B3G-SPK-LPI-E.m4 (e5978c17) 기본 토폴로지로; 커널 0009(0013 불필요); UCM installed-overlay/usr/share/alsa/ucm2 (conf.d/qcs6490/SAMSUNG…K14AS.conf + Samsung/GalaxyBook3Go/HiFi.conf); WirePlumber 대기 drop-in; initramfs 훅 book3go-no-q6v5-pas | CH §52, 52b-52f, T29-T29h | in image r111 (ce4faa82) | FOR THE IMAGE r111: 위 6가지 모두 | 설치본: 기본 항목 = typec-spk3b DTB + firmware_class.path=book3go-spk3e, 예비 book3go-typec-nospk. (2026-09-27 오후: 기본 토폴로지 E, 좌우 사용자 확인, WirePlumber 대기 = book3go-wait-audio.conf + wait-audio-card.sh, 음량 키 = xfce4-pulseaudio-plugin 한 단계(옛 xfce 키 바인딩 제거). 현재 기본 부팅은 book3go-chgled-nodp — §6 표) |
| I31 | 터치패드 느낌이 거칠다 (맥북처럼) | 해상도·드라이버는 정상(hid-multitouch, libinput, 16/mm). 기본 속도 0, 클릭은 오른쪽 아래 구역 방식 | `/etc/X11/xorg.conf.d/40-book3go-touchpad.conf` (속도 0.3, 두 손가락 클릭=오른쪽, 자연 스크롤, 탭, 입력 중 차단) + Xfce pointers.xml (Acceleration 6.5) | CH §53 | in image r111 (ce4faa82) | FOR THE IMAGE r111: fix_rootfs.sh 가 conf 파일 설치; pointers.xml 은 X8(데스크톱)과 함께 | 사용자 체감 확인 대기, 속도 조정 가능 / 갱신: 사용자 "뻑뻑, 뚝 끊김" → custom 가속 곡선(느릴 때 1.3배 → 빠를 때 약 2배). 포인터 관성은 libinput에 없음 / 갱신2: 여전히 뻑뻑 → 곡선 1.6배(느림)~2.4배(빠름) / **최종(사용자 "유지")**: 점 `0 1.6 3.3 5.1 7.0 9.0 11.1 13.3 15.6 18.0 20.4` step 1.0 — 이미지에 이 값 |
| I32 | exFAT 스틱·SD 카드 못 씀 | 커널 CONFIG_EXFAT_FS 꺼짐(is not set), 도구 없음 | 패키지 exfat-fuse 1.4.0-4, exfatprogs 1.3.2-1 (fuse3/libfuse3-4 3.18.2-1은 이미 있음) | 사용자 요청 2026-09-27 | 소스에 반영됨 | fix_rootfs.sh HAND_PKGS($LIVE) + provision_packages "$INST"; verify 27n | 없음 |
| I-SEC | 삼성 EC·전원·센서 기능(충전 상한, 핫키, 그립, 팬/성능 모드) 리눅스에 없음 (분석만) | 충전 상한은 윈도 EmuEC 소프트웨어 기능(리눅스에선 동작 안 함, 충전 멈춤 원인 아님). EC2(i2c14 0x62, gpio43)는 핫키 칩이며 "OS 준비" 신호 없음. 팬·성능 모드 없음. 그립 A96T396 드라이버 없음 | 없음 | T-SEC | **미해결** | notes/samsung-ec-drivers.md | P1 efivars 읽기 전용 확인(안전) → P2 충전칩 드라이버에 상한·감시 타이머(EmuEC 담당) → P3 EC2 핫키 드라이버+DT |
| I-KBD | Fn+F9(화면), Fn Lock 신호를 리눅스가 버림 | 키보드가 제조사 전용 신호(보고서 5, 0xFF7F:BF/BC/BD)만 보내고 뗌 신호 없음 | 새 HID 드라이버 hid-book3go-kbd: BF→KEY_DISPLAYTOGGLE+bl_power 토글(bl_toggle=1), BC/BD→KEY_FN_ESC+sysfs fn_lock. 설치본: `/lib/modules/7.3.0-rc3-dirty/updates/hid-book3go-kbd.ko`(md5 9d28b837…)+depmod+`/etc/modules-load.d/book3go-kbd.conf` | CH §50, T-KBD, T-KBD2 | in image r111 (ce4faa82) | 소스 `kernel-modules/hid-book3go-kbd/`. 이미지 반영: (a) patches/에 drivers/hid/hid-book3go-kbd.c + Kconfig `HID_BOOK3GO_KBD` + Makefile 줄, .config `CONFIG_HID_BOOK3GO_KBD=m`; 또는 (b) 커널 빌드 뒤 `make -C /root/kernel ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- M=kernel-modules/hid-book3go-kbd modules` → 두 트리 `/lib/modules/<rel>/updates/`에 복사, fix_rootfs.sh에서 depmod + modules-load.d 파일, verify에 modinfo vermagic·md5 검사 추가 | HID_QUIRK_INPUT_PER_APP 필수(없으면 입력 장치가 합쳐져 61 규칙·X 동작이 바뀜). 백라이트 DT에 enable-gpios 없음 → bl_power는 PWM 0으로 끔. 실제 누름 확인 대기 |
| I-TYPEC | 외장 모니터(오른쪽 USB-C)·충전 경로·핫플러그 | PD 칩(S2MM006)과 DP 전환 칩(PS8743B)을 리눅스가 제어하지 않음; 뽑으면 PD 칩이 도크 쪽 전원 경로를 끄고 안 켬, BQ25710 충전 전류 0 리셋 | kernel-modules/s2mm006 **v2.3** (ko md5 c4901ef5…, 소스 13752240…; 파라미터 dp=0 기본 = 모니터 연결 안 알림; v2.2 29b614c4…; v1 백업 /var/tmp/s2mm006.ko.v1), 시험 DTB -typec (md5 9ded254c…) | CH §51, 51b, 51c | in image r111 (ce4faa82) | FOR THE IMAGE: 모듈 v2.3 소스(dp=0, -typec 항목을 기본 부팅으로; 사용자 결정 2026-09-27, CH §51d)를 이미지 빌드에 넣고 DT 노드를 본 dts 로 병합. HDMI 는 커널 표시 수정(DPU: 외부 CRTC 에 DSPP 요구 안 하기 등) 뒤. 설치본 GRUB 기본값 = book3go-typec (2026-09-27, book3go-full 예비). r111 이미지: -typec DTS + s2mm006 v2.3(dp=0, charger=1)을 기본 항목으로. 남은 것: 충전 LED(겉모양), HDMI(커널 표시 수정) | 규칙: DP 시험 중 s2mm006 재적재 금지, 커널 계획 없이 xrandr/DP 실험 금지. 레지스터 0x4E: 0x12=소비, 0x09=공급 |
| I-LED | 충전 LED 가 리눅스에서 안 켜짐 | LED 는 PM8350C 3색 LED(LPG 1=빨강, 2=초록, 3=파랑; 사용자 확인). 리눅스엔 LED DT 노드가 없었고, LPG 드라이버가 부팅 때 끔 | DTB `...-typec-spk3b-hdmiboot-chgled.dtb`(md5 417dbcff…; 기본 hdmiboot + multi-led, 트리거 sbs-10-000b-charging-orange-full-green), GRUB 항목 book3go-chgled(**기본**, 예비 book3go-typec), `/etc/systemd/system/book3go-chgled.service`(부팅 뒤 트리거 다시 걸기) | CH §69, notes/charge-led-analysis.md | in image r111 (ce4faa82) (red/green split) | FOR THE IMAGE r111: 본 DTS 의 &pm8350c_pwm 에 multi-led 노드 병합, book3go-chgled.service 를 rootfs 에 넣고 enable | 밝기는 트리거 값 255/511(약 1/4). 백라이트 채널 4 는 그대로 ; **v2(사용자 요청: 충전 중 빨강·완충 초록·배터리 꺼짐)**: 단색 LED 2개(led@1 빨강 sbs-10-000b-charging, led@2 초록 sbs-10-000b-full) — r111 DTS 와 같은 글(빌더 합의). 설치본은 DTB `...-chgled-dpaudio-ledsplit.dtb`(md5 52f8f52f…)와 한 번 부팅 항목 book3go-ledsplit 만 준비, 아직 부팅 안 함(CH §69) |
| I-HDMI | 외장 모니터 화면 출력 실패(-119, 인식·EDID 는 성공) | 화면 합성 블록(믹서) 부족 + Xorg 색 행렬 때문에 색 보정 블록까지 요구 | patches/0010-0012 적용 msm.ko(md5 fcc6c97f…, initrd 포함) 설치본에 유지; `/etc/modprobe.d/s2mm006.conf` = `charger=1 dp=1`; Xfce displays /Notify=3(연결 시 자동 확장, 재연결 시험 대기), xfwm4 vblank_mode=xpresent(창 끌기 끊김 해결, 사용자 확인; 이전 glx), 외장 144 Hz 18 bpp(사용자 선택, Xfce Default 프로필에 저장; 59.95 Hz 도우미는 철회·이미지 제외; HBR3 불가 — 도크 DPCD 1.1, 5.4G×2, CH §65). "-119" 는 모드 설정마다 1번 나오는 로그 잡음 | CH §58-60, notes/hdmi-dpu-mixer-analysis.md | in image r111 (ce4faa82) | FOR THE IMAGE r111: 커널 빌드에 patches/0010-0012; s2mm006 v2.5(dp 기본 켬; v2.4 rekick 은 효과 없음) 소스; Xfce 기본값 Notify=3, vblank_mode=xpresent | 부팅 때 도크가 꽂혀 있어도 바로 화면: s2mm006 v2.5(시작 시 PD 칩 리셋, gpio78) + DTS pdic1 `reset-gpios = <&tlmm 78 GPIO_ACTIVE_HIGH>` — 설치본 기본 항목에 적용(2026-09-27, CH §62). FOR THE IMAGE r111: v2.5 소스 + DTS 한 줄. DP-1 debugfs dp_test_* 읽기 금지(커널 oops) |
| I-ADSP | 부팅 때 ADSP/CDSP 안 켜짐(소리 없음) | 11:44 재생성한 initrd 에 qcom_q6v5_pas 가 들어갔는데 펌웨어는 없음 → 초기 로드 -2 | 훅 `/etc/initramfs-tools/hooks/book3go-no-q6v5-pas` (q6v5_pas 를 initrd 에서 제외) | CH §52c, T29d | in image r111 (ce4faa82) | FOR THE IMAGE r111: msm 을 initrd 에 넣는 경우 같은 훅 또는 펌웨어를 initrd 에 | r111 initrd 확인 |
| I-MIC3 | 윈도는 3마이크 배열(TX_CODEC_DMA_TX_3)을 선언, 리눅스는 VA DMIC4/5 한 줄(물리 마이크 1개, 두 채널 99.87% 같음)만 | qcaucd7280.sys 해독: MICB 는 실행 중 설정, 1000–2850 mV 로 제한, 고정값 없음. txmic 시험(참조 TX 경로 + 1.8 V 바이어스): 데이터 없음, "All ports busy" — WCD938x SoundWire 캡처 경로가 이 커널에서 안 됨 | 없음 (txmic DTB 는 시험용, 이미지 제외) | CH §52g, 52h, 52i, 52l (T32/T32b/T33) | **미해결**. 진행: tx-port-mapping <1 2 3 3> 로 "All ports busy"(마스터 포트 4 off-by-one) 피함; DMIC 데시메이터 CLK_EN(bit5) 안 켜진 원인 = WCD DMIC 위젯에 입력 원천 없음(DAPM); 1회 시험 book3go-wcddmic 에 보드 위젯 "Digital Mic1-8"(바이어스 없음) 추가 → 스트림은 돌지만 신호 없음, 다음 후보는 MIC BIAS 1.8 V 경로. 사용자 승인: 소리 캡처 경로 레지스터 읽기 전용만 | — | 기본 부팅의 내장 마이크(DMIC4/5)는 그대로 동작 |
| I-HDMIAUD | 모니터(도크 DP→HDMI) 소리 | DT에 DP dai-link 없음 + LightDM 인사 화면의 PipeWire가 소리 장치를 잡아 사용자 PipeWire가 UCM 프로필을 못 만듦 | DT: &sound dp-dai-link (DISPLAY_PORT_RX_0 → &mdss_dp), mdss_dp #sound-dai-cells=0; UCM HiFi.conf HDMI1 장치(hw:,1, JackControl "DP0 Jack", 우선순위 200); lightdm 사용자 pipewire/pipewire-pulse/wireplumber 마스크; tplg E·모듈 0009 그대로 | CH §52j, T31 | in image r111 (ce4faa82) | FOR THE IMAGE r111: 병합 기본 DTS에 dp-dai-link, UCM, lightdm 마스크, 커널 패치 0014 v1→v3(잭 알림으로 XRUN; v3 는 실행 중 뽑은 뒤 prepare 거부 플래그 추가) — v3 시험 13:51 실패(DSP 멈춤) → **0015**(msm: PHY 끄기 전에 소리 해제 알림; 기계 드라이버: 잭 끊김 때 DSP DP 그래프 정지·닫기 + DP 소리 엔진 끄기) + **0015b**(q6apm-dai: 멈춘 스트림에 DSP 쓰기 금지) → 시험 2 통과, **이미지 기본에 DP dai-link 넣음**; WirePlumber 52-book3go-follow-default.conf(CH §77); **0015**(msm.ko fcf466f4: PHY 끄기 전 소리 뽑힘 알림 + 1초 대기; snd-soc-sc8280xp.ko ab2784d4: 잭 처리에서 DSP DP 그래프·DP 소리 엔진 정지/닫기) 14:43 시험 1: 포트는 깨끗이 닫힘·audio comp timeout 없음, 그러나 멈춘 스트림에 q6apm-dai 쓰기 ~2100번 → 5초 뒤 DSP 멈춤(-110), 재부팅까지 소리 없음(시스템 재시작 없음) → **0015b**(q6apm-dai.ko 9dadc103: prepared/running 일 때만 쓰기), 시험 2 14:56 통과(CH §76, §76b, §76c); WirePlumber 52-book3go-follow-default.conf(restore-target=false, follow-default-target=true; 저장된 "스피커" 기본이 HDMI 우선순위를 이기던 문제, CH §77) 이미지 대상; UCM v3(경로는 verb 에, dpaudio 의 Dummy Output 해결) + v4(HDMI1 장치를 ControlExists "DP0 Jack" 조건으로, nodp 에서 장치 없음 해결). Dummy output 원인 = lightdm 인사 화면 PipeWire(마스크로 해결) | 예비 항목 book3go-chgled-nodp |
| I-PWR | 전원 관리가 약함: 덮개 닫아도 아무 일 없음, 화면 안 꺼짐(DPMS 꺼짐), 배터리 위급 동작 없음 | fix_rootfs.sh §9y logind 전부 ignore(절전이 안 되던 시절 결정, "절전 되면 다시 볼 것") + xfce4-power-manager 설정 비어 있음. 커널 인자 clk_ignore_unused pd_ignore_unused·디버그 패닉 감시가 대기 전력 추가 | xfpm: 배터리 10분 화면 끔/15분 DPMS 끔, 전원 15/30분, 배터리 2분 뒤 20% 밝기, 5% 절전; 기본 항목 cmdline 에서 panic 인자 제거(43_book3go_test); 1회 시험 항목 book3go-noclkig(미실행); 절전 훅 /usr/lib/systemd/system-sleep/book3go-efs; powertop 설치 | notes/power-audit.md, CH §72 | in image r111 (ce4faa82) | — | 순서: ① xfpm 화면 끄기·위급 배터리 동작 ② 덮개 절전(EFS 확인 훅 포함, 닫기/열기 5회 시험 뒤) ③ 진짜 대기 전력 측정 ④ clk/pd_ignore_unused 제거 1회 시험 부팅. 최대 절전(hibernate) 비추천 |
| I-GFX | "그래픽이 약하다" (체감) | GL 은 정상(freedreno GL 4.6, glamor, xpresent, GPU 315–550 MHz 퓨즈 등급). 약점은 메모리(RAM 3.3 GB, 스왑 꽉 참), Vulkan 없음, 하드웨어 영상 디코드 안 씀. 부팅 GPU 오류는 8번 중 1번(첫 명령 전 CP 멈춤, SMMU 아님) | book3go-zram(md5 dae1de7b…, 크기 = RAM, zstd 우선) + /etc/sysctl.d/99-book3go-swap.conf(swappiness 180, page-cluster 0); snapd 3개 유닛 disable; Evolution 알림 자동 시작 Hidden; mesa-vulkan-drivers·vulkan-tools; mpv·ffmpeg + /etc/mpv/mpv.conf(hwdec=v4l2m2m-copy,no) | CH §71, notes/graphics-audit.md | in image r111 (ce4faa82) | FOR THE IMAGE r111: 위 파일·패키지 전부 + 커널 .config `CONFIG_ZRAM_BACKEND_ZSTD=y`(지금은 zstd 없음 → lzo-rle) | GPU 상한 550 MHz 올리지 말 것. Falkon: GL 은 하드웨어(freedreno, ANGLE, CH §71b); chrome://gpu 사용자 확인: 그리기·래스터·WebGL 하드웨어, 영상 디코드만 소프트웨어(QtWebEngine 는 VA-API 전용, venus 는 VA-API 없음) → 플래그 불필요. Firefox 156(Mozilla APT) 시험: 소프트웨어 디코드, 시험 중 노트북 멈춤·자동 재부팅(원인 미확정, CH §71c) → 중단, 이미지 제외. 사용자 설치 Chrome 154: chrome://gpu 는 영상 하드웨어라 표시하지만 실측 venus 미사용(소프트웨어), 설치본 전용. Chrome arm64 는 VA-API 만 빌드(V4L2 디코더 없음) → 브라우저 하드웨어 디코드 불가. YouTube 는 AV1 제공(venus AV1 없음): Firefox ~37%, Chrome ~51% CPU. 사용자 설치 enhanced-h264ify: avc1 이지만 렌더러 ~77%, 여전히 소프트웨어. 브라우저는 사용자가 관리(Firefox·Chrome 설치본 전용, 이미지 제외). 하드웨어 경로 = mpv + yt-dlp(H.264 1080p, v4l2m2m 확인, CH §71d; 이미지 후보: yt-dlp·nodejs·/etc/yt-dlp.conf·mpv.conf). 부팅 GPU 오류는 devcoredump 5분 안에 수집 |
| I-UPD | 업데이트(apt·unattended-upgrades)가 고친 것을 되돌릴 수 있음 (§81: ubuntu-desktop 설치 때 alsa-base 가 소리를 끔) | 패키지 파일을 직접 고쳤음: alsa-base.conf·40_custom·bluetooth/mpv conffile, 커널 패키지 안의 msm.ko·q6apm-dai.ko | dpkg-divert --local 4개, 패치 모듈 updates/ 복사, 펌웨어 패키지 hold, 우분투 커널 핀 -1, 점검 스크립트 book3go-postupdate-check + apt Post-Invoke + 부팅 유닛 | CH §82 (재설치 시험 통과) | 파일 반입 필요 | installed-overlay/usr/local/sbin, etc/apt/{apt.conf.d,preferences.d}, etc/systemd/system, usr/local/share/book3go | r111: 빌더에 전달함, 이미지 매니페스트는 이미지에서 새로 생성 |
| I-GNOME | 데스크톱을 Xubuntu → Ubuntu GNOME 으로 (사용자 결정 16:40) | ubuntu-desktop 이 alsa-base 를 끌고 와 소리 꺼짐, gdm 인사 화면 PipeWire 가 소리 장치 점유, §80 fcitx 환경 파일이 Ptyxis 한글 막음 | gdm3, Ptyxis 94x22, ibus-hangul(한/영 키만), Chrome 기본(mimeapps + 즐겨찾기), snapd/firefox 핀 -1, alsa-base install 줄 주석+divert, gdm PipeWire 마스크, fcitx.conf 미포함, 터치패드 속도 0.0. 제외: 17:09 배율 작업(/etc/dconf/profile/gdm + scaling-factor, 인사 화면 깨져 되돌림), fcitx5. 스크롤 shim·인사 화면 100% 는 뒤에 해결되어 r111 포함 (I-SCROLL, I-GREETER) | CH §81·§84 | r111 대상 (R111-PLAN 맨 위 목록) |
| I-DPU16 | GNOME 에서 144 Hz DP + 패널 동시 사용 시 화면 멈춤 | msm DPU 가 주/커서 평면을 모든 CRTC 에 광고 → mutter 가 평면을 CRTC 사이로 옮김 → DRM "switching CRTC directly" 거부 (-119 는 0012 무해 잡음) | 패치 0016 (평면을 자기 CRTC 에 묶음), msm.ko 99da5240, 멈추던 배치로 2번 시험 통과 | CH §83 | 커널 재빌드 필요 → r111 늦은 단계(updates/msm); r112: in the image (0016 msm.ko also in the live tree updates/msm + live initrd) |
| I-USBC-R | 오른쪽 USB-C 로 충전 안 됨 (사용자 16:20) | 원인: 왼쪽 PDIC 의 충전 스위치(0x4E=0x12)가 뽑은 뒤에도 켜져 있었음 (공급 전용 가설은 틀림) | s2mm006 v2.6 "forced C path off" (source 8eb68248, 설치본 ko 2e209d6a, r111 빌더 strip ko 8d4d3668; 원인: 윈도처럼 쉬는 포트의 충전 경로를 끔) | CH §85 | **r111 포함**. 해결 (오른쪽 충전·재연결·도크 확인; 충전 전류 +A·LED·왼쪽→오른쪽 순서는 배터리 100% 아래에서 추가 확인) |
| I-GREETER | 로그인 화면이 125%(자동 배율) | Ubuntu 26.04 gdm 인사 화면은 동적 사용자 gdm-greeter(홈은 부팅마다 지워지는 tmpfs), 설정은 /var/lib/gdm3/seat0/config 만 읽음 | monitors.xml md5 0dcce8bb(eDP 단독 + eDP+DP 둘 다 배율 1): 이미지는 /var/lib/gdm3/.config 에 넣어 첫 부팅 이전(migration)이 seat0/config 로 옮김 + 사용자용 /etc/xdg/monitors.xml. /etc/dconf/profile/gdm·scaling-factor 는 빼기(인사 화면 깨뜨림) | CH §85 끝, §84 | **r111 포함**, 사용자 확인(로그인 화면 100%); r112: in the image (fallback unit book3go-greeter-monitors copies monitors.xml into seat0/config if missing) |
| I-SCROLL | GNOME 터치패드 스크롤이 너무 빠름 | mutter/libinput 에 터치패드 스크롤 배율 설정 없음 | shim b3g-scroll(LD_PRELOAD 을 gnome-shell 에만, 터치패드만 배율 0.4 — 0.5→0.4 사용자 최종) + drop-in org.gnome.Shell@.service.d(먼저 쓴 @wayland 이름은 안 읽힘) + Chrome --enable-features=WaylandTouchpadUnscaledScrolling(부드러운 스크롤 끄기는 효과 없음) | CH §81 | **r111 포함**, 사용자 확인 |
| I-BTSW | 블루투스 이어폰 연결해도 소리가 스피커로 | WirePlumber 가 저장된 기본 출력에 +30000 가산 | /usr/share/wireplumber/scripts/book3go-bt-autoswitch.lua (2acd0915) + 53-book3go-bt-autoswitch.conf (443ea706). /etc/wireplumber/scripts 는 검색 안 됨 → 10초 Dummy | CH §87 | **r111 포함**, 사용자 확인 |
| I-LOCALE | 한국어 화면 + 영어 폴더 이름 | — | LANG=ko_KR.UTF-8, user-dirs.locale=en_US, autoinstall locale ko_KR, 한국어 언어 팩 | CH §86 | **r111 포함** |
| I-POWEROFF | 시스템 종료하면 꺼지지 않고 다시 켜짐 (사용자 2026-09-28) | 펌웨어의 EFI ResetSystem(끄기)이 재시작을 함. 커널이 EFI 런타임을 켜 두면 arm64 끄기가 PSCI 보다 EFI 를 먼저 씀 (efi_poweroff_required) | /etc/default/grub.d/99-book3go-cmdline.cfg 에 `efi=noruntime` 추가 (md5 3cc2d234, 사용자가 직접 수정 + update-grub). EFI 변수는 uefisecapp 경유라 그대로 | CH §89 | **r113 이미지에 반영(설치 트리만, verify 30a)**. USB 항목(0/1)에는 없음(30b) (설치 중 efibootmgr 가 Boot0002 를 씀; 설치본에서 noruntime 상태 efibootmgr 확인 뒤 r114 검토). 실제 끄기 확인은 사람 필요 |
| I-HPJACK | 3.5mm 이어폰을 꽂아도 소리 설정이 이어폰용으로 안 맞음 | alsa-lib 1.2.15.3 는 Include 의 EnableSequence 를 장치 자신의 cset 뒤에 붙임 → 사용자 파일에서 wcd938x 의 'RX HPH Mode' CLS_H_ULP 가 로컬 CLS_H_LOHIFI 뒤에 실행 | 이미지: 파생 HiFi.conf (bf20a6d2) + 새 HeadphoneTune.conf (7d056f7e, 조정 cset 4개를 마지막 5번째 include 로). 경로 cset 은 사용자 파일(bac6ddea)과 바이트 동일. 두 파일 dpkg-divert --local --no-rename, diversions.list 3줄, manifest.md5 200줄 | 설치본은 사용자 수준(~/.local/share/book3go-ucm2 + ALSA_CONFIG_UCM2), 실제 순서는 ULP 가 마지막 | **이미지 r114(007955c1) 이후 모든 이미지에 있음(r116 포함)** | fix_rootfs_r111.sh put 줄 + fix_rootfs_r114.sh a 단계 + r111-late.sh 매니페스트 목록 (CH §90, installed-overlay/headphone-r114/) | r114 설치 뒤 듣기 시험이 판정 |
| I-MODEMSTOP | 모뎀 서비스 멈춤이 최대 300초 걸릴 수 있음 (hung_task_panic=1 은 120초에 발동) | book3go-modem.service TimeoutStopSec=300 | TimeoutStopSec 60 (기록된 멈춤 13번: 0.68–5.72초), 유닛 md5 77770b96 | — | **이미지 r114(007955c1) 이후 모든 이미지에 있음(r116 포함)** (verify 31d) | installed-overlay 유닛 + fix_rootfs_r114.sh (CH §90) | — |
| I-WGTOOLS | WireGuard 도구(wg, wg-quick) 없음 (사용자) | — | wireguard-tools 1.0.20250521-1ubuntu1 (resolute/main, installed-overlay/r115-debs-urls.txt), 두 트리. nftables/iptables 없음 | — | **이미지 r115 (9a68eb6c)**, verify 32h | r115build.sh r115fix | 전체 터널은 r116 |
| I-WGKERNEL | 커널에 WireGuard 없음 | — | CONFIG_WIREGUARD=y (.config e60fc4d3; ip_tunnel, libchacha 도 내장) | — | **커널 재빌드 완료, 이미지 r115**, verify 32a-32d | patches/config/r115-wireguard.diffconfig | 분할 터널 실기 시험 필요 |
| I-NFTABLES | nft(nftables) 없음 — wg-quick 전체 터널이 쓰는 도구 (사용자) | — | nftables 1.1.6-1 + libnftables1 1.1.6-1 + libnftnl11 1.3.1-1 (ports.ubuntu.com resolute/main, installed-overlay/r116-debs-urls.txt), 두 트리, nftables.service 꺼 둠. iptables 없음 | — | **이미지 r116 (9c5db938)**, verify 33d | r116build.sh r116fix | 실기 `nft list ruleset` 확인 필요 |
| I-WGFULLTUNNEL | 전체 터널(AllowedIPs 0.0.0.0/0) 불가 — 정책 라우팅·nf_tables 없음 | — | .config e60fc4d3 → 6a9a8f35: IP_ADVANCED_ROUTER, IP_MULTIPLE_TABLES, IPV6_MULTIPLE_TABLES, FIB_RULES, NF_CONNTRACK_MARK, NF_TABLES_INET/IPV4/IPV6, NETFILTER_NETLINK =y; NF_TABLES, NFT_CT, NFT_FIB(+INET/IPV4/IPV6), NFT_COMPAT, XT CONNMARK, XT comment =m (새 모듈 9개). NFT_REJECT/NAT/LOG/MASQ 없음 | — | **커널 재빌드 완료, 이미지 r116**, verify 33a-33c | patches/config/r116-kernel.config, r116-fulltunnel.diffconfig | 전체 터널 실기 시험 필요 |
| I-GMUSTUB | GMU 장치에 드라이버 없음 → gcc/gpucc sync_state 대기, 안 쓰는 GDSC 안 꺼짐 | GMU 가 드라이버 없이 쓰임 | 패치 0017 빈 드라이버 + msm.gmu_sync_stub (기본 1, =0 이면 r114 동작) | — | **이미지 r115, 실기 미확인**, verify 32i | patches/0017-… , msm.ko 5cf414bc | README §3.144 사람 확인 c-i |
| I-ESP4K | r116 설치가 "설치된 척"만 함, BIOS 에 ubuntu 항목 없음 (사용자 2026-09-29) | 4K 섹터 LUN0 에 200 MiB FAT32 ESP = 51,068 클러스터(< 65,525) → 펌웨어가 못 읽음 (README §3.148) | ESP 512 MiB, 두 설치기(계산 130,784 / realinst 실측 fsck 130,752 클러스터) + 이동식 대체 경로 debconf grub2/no_efi_extra_removable=false | 설치본은 r116 이 덮은 상태(복구 절차 R111-PLAN r117 A) | **이미지 r117 (8a9c38a7a3b9d8a0984d9d2bc75b765d)**, REALINST 단계별 게이트; grub-install·BOOTAA64.EFI·펌웨어 부팅은 실기 미확인 | patch_subiquity_storage_r117.py, fixtures/test-r117-storage-layout.py, r117build.sh r117fix | README §3.149 사람 확인 a-e |
| I-EFSGUARD2 | curtin EFS 방어가 커널이 GPT 를 아직 읽지 않은 디스크를 못 알아봄 (r117 개발 실행 3 이 임시 미끼를 지움) | r112 규칙은 sysfs PARTNAME 만 봄 | 디스크 위 GPT 직접 읽기 + UFS LUN0 확인, 모르면 거부 | — | **이미지 r117**, 9가지 fixture 를 두 snap 의 실제 block_meta.py 에 | patch_curtin_efs_guard_r117.py, fixtures/test-r117-efs-guard.py, r117-guard-shipped.sh | r116 이하 스틱으로 복구 설치 금지 |
| I-LIVEGUI | 라이브 세션 125%, 비밀번호 창, 설치기가 안 뜸 (사용자 2026-09-29) | monitors.xml 없음 + mutter 분수 배율 기본; 자동 로그인 실패 뒤 greeter(추정); 설치기 원인은 미증명 | monitors.xml(배율 1) + 정수 배율 dconf, gdm TimedLogin 3초, 절전 뒤 잠금 끔, 새 설치기 실행기 + polkit 11-book3go-installer-server.rules + 앱 목록 항목. SSH용 라이브 비밀번호는 유지 | monitors.xml 은 설치본에서 사용자가 확인한 파일(배율 1) | **이미지 r117 (라이브 트리만)**, 실기 미확인 | fix_rootfs_r117_gui.sh, fixtures/r117-gui/ | README §3.149 사람 확인 f-i |
| I-HSMIC | 헤드셋 마이크(이어폰 마이크) | Mic Jack, HeadphoneMicEnableSeq + TX_CODEC_DMA_TX_3 미구성 | 없음 | — | **미해결** (future) | — | 다음 라운드 후보 |

### 2.2 설치본 전용 (이미지 제외 — 사용자 결정)

> r111 은 Xubuntu 가 아니라 GNOME 을 싣는다 → X1–X14 는 설치본 전용 기록으로 남는다.

| # | 무엇 | 설치본 적용 | 이미지 반영 상태 | 비고 |
|---|---|---|---|---|
| X1 | Lubuntu(LXQt/SDDM) 설치 → 이후 Xfce(Xubuntu 구성요소) + LightDM으로 교체 | CH §19-20, 32, 33, 45 | 설치본 전용, 이미지 제외 (사용자 결정 2026-09-27: Xubuntu·QTerminal 모두 이미지 제외) | "lubuntu는 이번 부팅환경만 반영하고, 이미지에는 반영하지마". xubuntu-artwork/default-settings는 plymouth → initramfs 재생성 때문에 제외. autoremove 미실행 |
| X2 | fcitx5 + hangul (한/영, Shift+Space) | CH §31 | 설치본 전용(이미지 제외) | home-template/ 에 설정 사본; r112: in the image (fcitx5 absent from both trees, checked in both) |
| X3 | Falkon 웹 브라우저 | CH §43 | 설치본 전용(이미지 제외) | postinst가 `/usr/share/qt5` 없어서 실패 → mkdir 후 configure |
| X4 | QTerminal 기본 터미널 | CH §39, 39 update, 45 | 설치본 전용, 이미지 제외 (사용자 결정 2026-09-27: Xubuntu·QTerminal 모두 이미지 제외) | x-terminal-emulator만으로는 부족, pcmanfm-qt·xdg-terminals.list·Xfce helpers.rc |
| X5 | gvfs-backends ("Network" 아이콘) | CH §35 | 설치본 전용(이미지 제외) | "Computer" 아이콘은 없이도 동작 |
| X6 | 사용자 공간 도구 99개(alsa-utils, pipewire, mesa-utils, glmark2, v4l-utils, iw 등) | CH §10 | 설치본 전용(이미지 제외) — 제안만 (R111-PLAN 6항) | 이미지에 넣으려면 `provision_packages "$INST"` 온라인 설치, --no-install-recommends |
| X7 | 오프라인 deb 반입 절차 (`%3a` epoch 이름) | CH §10, T5 | 설치본 전용(이미지 제외) | 절차 기록용 |
| X8 | 데스크톱 단축키(LXQt/Xfce), 배경, 패널, 아이콘 신뢰 표시 | CH §32, 33, 45 | 설치본 전용(이미지 제외) | 데스크톱을 이미지에 넣게 되면 기본값으로 재검토 |
| X9 | 시험용 GRUB 항목 43_book3go_test (mic, spk, spk2), 시험 스크립트(book3go-mic-test, book3go-spk-tone-test, book3go-fn5-test, audio-reload) | CH §21-26, 33b | 설치본 전용(이미지 제외) | 스피커가 들리면 spk/spk2 중 하나만 이미지로 |
| X10 | polkit 인증 에이전트 xfce-polkit(+autostart), 한국어 언어 지원 패키지 | CH §54 | 설치본 전용(이미지 제외) | Xubuntu 전용 문제. 이미지 기본 데스크톱(GNOME)은 gnome-shell 내장 에이전트가 있어 해당 없음 |
| X11 | Xfce 패널 배터리 % 표시: xfce4-power-manager-plugins + 패널 plugin-19(시계 앞), show-panel-label=1 | CH §55 | 설치본 전용(이미지 제외) | Xubuntu 패널 설정. 배터리(sbs-10-000b)는 upower 에 이미 보임 |
| X12 | Xfce 트레이 유선망 아이콘 중복 제거: 숨김(hidden-legacy-items) 해제, nm-applet 을 --indicator 로 실행(~/.config/autostart/nm-applet.desktop). 로그인 때 SNI 감시자보다 먼저 뜨면 옛 방식 아이콘도 생기므로 ~/.local/bin/nm-applet-sni 가 감시자를 기다린 뒤 실행 → SNI 아이콘 하나만 생김 | CH §56, §67, §66 | 설치본 전용(이미지 제외) | Xubuntu 패널 설정. nm-applet 은 하나, 트레이가 SNI+XEmbed 로 두 번 표시했음 |
| X13 | .deb 설치 프로그램: gdebi(gdebi-gtk) 설치 + application/vnd.debian.binary-package 기본 프로그램 gdebi.desktop (사용자 계정) | CH §57 | 설치본 전용(이미지 제외) | Xubuntu 전용. pkexec 정책 com.ubuntu.pkexec.gdebi-gtk + xfce-polkit(X10) 로 권한 상승. 첫 암호 창이 키 입력을 안 받았다가 이후 정상 — 원인 미상(클릭 포커스 또는 입력기) |
| X14 | 상단 패널 음량 아이콘: xfce4-pulseaudio-plugin 을 plugin-20 으로 배터리와 시계 사이에 추가, 음량 키 단축키 켬(enable-keyboard-shortcuts=true) | CH §68 | 설치본 전용(이미지 제외) | pipewire-pulse 경유. 음량키(XF86AudioRaise/Lower/Mute)는 이 플러그인이 처리 |
| X15 | 한/영 키로 한/영 전환: fcitx5 TriggerKeys=Hangul+Shift+Space, hangul.conf(한자키 Hangul_Hanja/F9). 키는 HID LANG1→KEY_HANGEUL→X Hangul 로 추정(설명자 근거), xkb/hwdb 변경 없음 | CH §80 | **FOR r111** (사용자 확인 대기) | home-template/.config/fcitx5/{config,profile,conf/hangul.conf} → /etc/skel/.config/fcitx5/ |

---

## 3. 시행착오 (실패한 시도와 교훈)

| 시도 | 결과 | 교훈 |
|---|---|---|
| 키보드 규칙을 `event*`에만 적용 (T8) | GUI 키보드 여전히 안 됨 | libinput은 부모 inputN의 태그를 본다. `input*\|event*` 둘 다 |
| 실시간 토폴로지 교체 `book3go-audio-reload idp` (T15, CH §22) | 카드 해제 순간 APM 응답 없음(-110), default로 되돌려도 카드 없음 | 실시간 재로드 금지. 토폴로지는 부팅 인자 `firmware_class.path`로만 |
| 마이크 바이어스 경로 변경 DTB (T16, CH §23) | 4개 마이크 모두 정확히 0 | 바이어스 가설 반증. 중단 조건에 따라 멈춤 |
| 충전: pmic_glink 없어서 PD 협상 실패 가설 (T28, CH §46) | DSDT에서 PMGK `_STA=0`, PD는 I2C 0x76 칩 + EC | 윈도 펌웨어 표를 먼저 본다. 묶일 장치 없는 DT 노드는 만들지 않는다 |
| apt 대기를 "인터넷 없음"으로 판단 (T27, CH §41) | 게이트웨이·8.8.8.8 응답함. 실제는 resolv.conf에 빌드 DNS 고정 | 진단 전에 측정. 빌드 호스트 설정이 트리에 새지 않는지 검사 항목으로 |
| LXQt 최소 설치 (T10, T16, CH §32) | 아이콘 테마·pkexec·xdg-utils·gvfs·로캘 없음 → 아이콘 깨짐, 밝기키 실패, 패널 CPU 82% 무한 루프(없는 lubuntu-update.desktop) | 최소 세트는 기본 설정이 참조하는 것까지 포함해야 한다. pkexec·로캘은 이미지로 |
| 상태표시줄 검음을 그래픽 가속 탓으로 (T11) | 가속 켠 채로도 새 세션은 정상 | 실행 중 세션만의 문제. 재로그인으로 먼저 확인 |
| 오프라인 `apt-get install ./x.deb` (T5) | "Unable to fetch" | 저장소와 같은 버전이면 apt가 원격 URI를 씀. epoch는 `%3a` 이름으로 캐시에 |
| Lubuntu 289개로 설치 (T6) | "Unable to fetch" | 설치된 라이브러리 5개 + bubblewrap을 -updates 버전으로 추가해야 함 |
| iris PC_READY 대기 2.5ms→150ms (T23) | 1/5, 효과 없음 | 시간 문제가 아님. 명령 기록으로 FLUSH 무응답 찾음 → venus 5/5 |
| 스피커 비트클럭 패치 0009만 (CH §37-38) | 같은 1001006 | 토폴로지 인터페이스 종류(SDR→LPAIF)가 실제 원인. 복사한 보드의 칩 계열 확인 |
| 스피커 MI2S1 → MI2S2 (CH §41, 41b) | 둘 다 오류 없이 재생, 둘 다 안 들림 | 배선·클럭·앰프 GPIO는 신호상 정상. 원인은 미상 — 핀 가설을 계속 바꾸지 말고 증거를 먼저 |
| hwdb를 빌드 chroot에서 컴파일 (R111 touchpad 추가 절) | qemu에서 105바이트 빈 hwdb.bin → 모든 hwdb 조회가 비게 됨 | 빌드 중 컴파일 금지, 부팅 때 systemd-hwdb-update에 맡김. verify가 빈 파일을 잡는다 |
| 터치패드 스크립트 첫 판 (T19) | 끈 장치를 다시 못 켬(“∼” 표시) | xinput 목록 파싱에 숫자만 남기기. verify 27k 실패 픽스처로 보존 |
| 단축키 데몬 재시작 `pkill -x` (T19) | 불발 | 프로세스 이름 확인 후 사용 |
| QTerminal 기본값을 x-terminal-emulator로만 (CH §39) | 여전히 xterm | 파일 관리자·데스크톱이 각자 설정을 가진다 |
| QuickExec 설정을 실행 중 수정 (T18) | pcmanfm-qt 종료 시 덮어씀 | 설정 파일은 해당 앱이 꺼진 상태에서 고친다 |
| Falkon 설치 (CH §43) | postinst 실패 (qt5 디렉터리 없음) | 추천 패키지 없는 시스템에서 postinst 가정 확인 |
| xubuntu-artwork/default-settings (CH §45) | plymouth 끌어옴 → initramfs 재생성 위험 | 우리 커널 initramfs를 건드리는 패키지는 제외 |
| 0014 v1: 잭 꺼짐 동안 BE prepare 거부 (CH §52k) | 부팅 때 PipeWire UCM 검사 실패 → Dummy Output | 거부는 실행 중 뽑은 뒤에만(v3 플래그) |
| 0014 v3 로 재생 중 HDMI 뽑기 (T31c, CH §52l) | DSP APM/PRM 멈춤(-110), 스피커 포함 모든 소리 죽음 | 재생 중 DP 싱크가 사라지면 DSP 가 멈춘다. msm DP 소리 수명 작업 전엔 DP 소리 기본 금지 |
| UCM HDMI1 무조건 선언 (CH §52l) | nodp 부팅에서 소리 장치 0개 | PipeWire 는 프로필의 모든 PCM 을 연다. UCM 장치는 하드웨어 있을 때만(ControlExists) |
| WirePlumber HDMI nosuspend (CH §74) | 뽑을 때 audio comp timeout·화면 멈춤 | 되돌림. 꽂은 뒤 ~5초 검은 화면은 PipeWire 유휴 정지(겉모습만) |
| sudo -S 헤어스트링 + heredoc 으로 파일 쓰기 (CH §73) | 파일에 비밀번호가 들어감 | /tmp 에 쓴 뒤 `install`. 비밀번호가 파일로 가는 경로 금지 |
| 전달된 승인으로 SSH 설정 변경 (T7) | 권한 분류기 거부 | 설정 변경은 사용자 직접 승인 |

---

## 4. r111 빌드 체크리스트 (순서)

빌드는 사용자 승인 뒤에만. 이 절은 순서만 정한다.

1. **커널 재빌드** (하나로 묶어 한 번에)
   - `.config`: `CONFIG_VIDEO_QCOM_IRIS=n` (VENUS=m 유지), `CONFIG_INPUT_UINPUT=m`.
   - `patches/0009-book3go-sc7280-mi2s-bclk.patch` 적용 (md5 49d56a5a…). 기본(codec-DMA) 경로에는 영향 없음.
   - 외부 모듈 두 개를 같은 커널로 빌드해 넣기: `hid-book3go-kbd` (I-KBD), `kernel-modules/s2mm006` **v2.5** (I-TYPEC; 옛 v2.3 기재는 낡음 — 전체 현재 목록은 R111-PLAN 머리의 "r111 현재 목록"). 전체 목록: IRIS=n, 0009, hid-book3go-kbd, s2mm006, UINPUT=m.
   - 확인: `modinfo venus-core`에 sc7280, `qcom_iris` 없음, `/dev/uinput` 생김.
2. **step7 (dtb deb 2.1)**: .dts가 바뀌면 DTB를 다시 만든 뒤에 step7을 돌린다(r110 교훈). modem, modem-audio-rtc 포함 확인.
3. **펌웨어 반입**
   - `firmware-extra/modem_pr/` (151개, MANIFEST.md5) + `firmware-extra/kodiak/qdsp6m.qdb` → 두 트리 `/lib/firmware/qcom/sc7280/samsung/galaxybook3go/`. **비공개 파일**.
   - 스피커 tplg(`topology-src/B3G-SPK.m4` → 73f08983…)는 시험 경로 `/usr/lib/firmware/book3go-spk/`에만 (기본 토폴로지 교체 금지).
4. **fix_rootfs.sh 추가분** (2026-09-27 소스에 반영됨: 9k2b, 9k2c, 9k3, 9k3b)
   - tqftpserv linebuf drop-in (두 트리).
   - 70-book3go-v4l2.rules에 venus 이름 줄.
   - modem_pr·qdsp6m.qdb 복사 단계 (3번).
5. **시간대**: autoinstall.yaml이 아니라 fix_rootfs.sh 9k3b에서 설치 트리 /etc/localtime으로 반영 (I25 참고).
6. **verify.sh**: 위 4·5번마다 새 검사 + 실패 픽스처. 27m 추가(I21/I22/I23/I25). 기존 27a-27l, 23h, 26f 통과.
7. **이미지 산출**: 출력 경로 고정, md5 기록, README에 새 절(네 소제목).
8. **실기**: 설치(I2·I3 확인) → 첫 부팅에서 kbd-retrigger·hwdb 조회 → venus 5/5 → 모뎀 대역 → EFS 불변.

---

## 5. 정책 (사용자 지시, 상시)

사용자 원문 (2026-09-27): "지금까지 해결해둔거 이미지에 반영해둘 수 있도록 문서에 기록해놔. 그리고 향후에도 이 정책 유지해"
이전 지시 (2026-09-26): "위의 시행착오 혹은 향후 시행착오도 다음 이미지에 반영할 수 있도록 기록 잘 해놔"

1. 설치본에서 고친 것은 **같은 날** 다음 세 곳에 남긴다.
   - `installed-overlay/` — 바뀐 파일 사본 (설치본 경로 그대로) + `installed-overlay/CHANGES.md`에 절 (무엇, 왜, 되돌리기, 이미지 대응 위치).
   - **이 문서 §2 표**에 한 줄 — 이미지 반영 상태 5개 값 중 하나와 반영 위치.
   - 실패한 시도는 `notes/installed-trial-log.md`와 이 문서 §3에 한 줄 + 교훈.
2. 실패한 시도도 기록한다. 되돌렸어도 기록한다.
3. 소스에 옮기면 상태를 "소스에 반영됨"으로 바꾸고 fix_rootfs.sh 줄·verify 검사 id를 적는다.
4. 비공개 파일(driver_export 유래)은 표에 표시하고 공개하지 않는다. 비밀번호·Wi-Fi 자격 증명은 어디에도 적지 않는다.
5. 새 수정이 들어올 때마다 이 문서를 갱신한다.
6. (2026-09-27 추가) 답할 때마다 푸시 알림. 커널 빌드는 항상 icecc(우분투 PC <ICECC_SCHEDULER>). 큰 이미지 회차는 모니터 5개 이상.
7. 패키지 업데이트는 고친 것을 조용히 되돌릴 수 있다 → 패키지 소유 파일은 dpkg-divert, 패치 모듈은 updates/, 확인 훅(CH §82).

### 상태별 줄 수 (2026-09-27 19:10 다시 셈; I 52줄 + X 15줄)

> r111 빌드 뒤 (2026-09-27): 소스에 반영됨 25줄 + 위 14줄(I23 .config·I24b·I26·I31·I-KBD·I-TYPEC·I-LED·I-ADSP·I-HDMI·I-HDMIAUD·I-PWR·I-GFX·I28·I30) = in image r111 (ce4faa82). 미해결 4줄·X 15줄은 그대로. 아래 표는 빌드 전 셈.

| 상태 | 줄 |
|---|---|
| 소스에 반영됨 | 25 (I1-I23, I25, I32; I23은 커널 .config 남음) |
| 커널 재빌드 필요 (r111 커널/늦은 단계) | 5 (I24 0009, I26, I-KBD, I-HDMI 0010-0012, I-DPU16 0016; I23 .config·I-HDMIAUD 0014/0015/0015b 도) |
| 파일 반입 필요 | 1 (I-UPD) |
| 설치본 적용 → r111 포함 | 14 (I24b, I31, I-TYPEC, I-ADSP, I-LED, I-PWR, I-GFX, I-HDMIAUD, I-GNOME, I-USBC-R, I-GREETER, I-SCROLL, I-BTSW, I-LOCALE) |
| 다른 줄로 해결 | 3 (I27→I24b, I28→I-TYPEC/I-LED, I30→I-TYPEC/I-HDMI) |
| 미해결 | 5 (I29, I-SEC, I-MIC3, 유선 이어폰 마이크(CHANGES.md:1428), NFT_REJECT/NFT_LOG(patches/config/r133-kernel.config에 없음, r139에서 넣는 중)) |
| 설치본 전용(이미지 제외) | 15 (X1-X15) |

> 2026-10-26: I30b 해결(s2mm006 dp=1 + msm 패치, 144Hz, README §3.167/§3.173) → 미해결에서 뺌.

## 6. 현재 부팅 체인 (설치본, 2026-09-27 오후)

| GRUB id | 역할 | DTB / 비고 |
|---|---|---|
| book3go-chgled | **기본 (saved_entry, 15:05~)**, DP 소리(dpaudio) + 0015/0015b | …-typec-spk3b-hdmiboot-chgled-dpaudio.dtb (md5 7c90c0c1…) = typec + 스피커 핀 + pdic1 reset-gpios(tlmm 78) + RGB LED + DP 소리 dai-link; 토폴로지 E (firmware_class.path=book3go-spk3e) |
| book3go-chgled-nodp | 예비 0 (DP 소리 없음; 13:53-15:05 기본) | …-chgled.dtb (417dbcff…, DP 소리 없음) |
| book3go-typec | 예비 1 | typec-spk3b-hdmiboot (LED 없음) |
| book3go-typec-noreset | 예비 2 | reset-gpios 없는 typec-spk3b (부팅 때 도크 HDMI 안 잡힘) |
| book3go-typec-nospk | 예비 3 | 스피커 핀 없는 typec |
| book3go-full | 예비 4 | 옛 기본 (modem-audio-rtc) |
| book3go-dpaudio | 1회 시험(완료) | chgled 와 같은 DTB 7c90c0c1… (DP 소리) |
| book3go-wcdtx | 1회 시험 | WCD938x TX 경로 + tx-port-mapping <1 2 3 3> (T32) |
| book3go-wcddmic | 1회 시험 (현재 시험) | nodp DTB + WCD TX 경로 + "Digital Mic1-8" 보드 위젯, 바이어스 없음, DTB bad1029d… (T33: 스트림은 돎, 신호 없음) |
| book3go-noclkig | 1회 시험 (준비, 미실행) | 기본과 같음, clk/pd_ignore_unused 없음 |
| book3go-hbr3 / book3go-led | 1회 시험(완료) | HBR3 불가 확인 / 충전 LED 시험 |

18:40~ 모든 항목에서 s2mm006 v2.6 (updates/, ko 2e209d6a; 오른쪽 충전, CH §85). 19:10 현재 데스크톱 GNOME/gdm. r111 이미지 기본 항목 cmdline: `console=tty0`, quiet splash 없음 (비교 결과 판정).

되돌리기: `grub-set-default book3go-chgled-nodp` (DP 소리 끄기) 또는 `book3go-typec`. 1회 항목(book3go-led, -txmic, -hbr3, -hdmiboot, -wcdtx, -wcddmic, -noclkig)은 시험 전용. HDMI 소리: 0015+0015b 시험 2 통과(15:00)로 기본 켜짐(book3go-chgled); 문제 시 `grub-set-default book3go-chgled-nodp`. HDMI 1초 깜빡임은 DP 소리 부팅에서만, nodp 에선 없음(사용자가 wcddmic 부팅에서 확인). 시험 2(14:56): 다시 꽂을 때 외장 깜빡임 없음, 뽑을 때 내부 화면 한 번 깜빡(사용자 수용).

15:00 기본 부팅: 모두 정상, 단 부팅 때 모니터 미감지(s2mm006 리셋 6.12–6.91 s, 8.37 s hpd 0, 이후 보고 없음) → HDMI 다시 꽂기로 화면·소리 복귀(사용자 확인). 재발 시에만 s2mm006 HPD 재조회 검토(CH §76c, §79).

남은 과제: 외부 마이크(WCD 아날로그 경로), 대기 전력 측정, noclkig 시험, GPU 부팅 오류(8번 중 1번), 부팅 때 모니터 감지(재발 시에만 s2mm006 HPD 재조회), verify.sh:1395 덮개.
2026-09-27 16:25: 설치된 노트북은 이제 Ubuntu GNOME(gdm3, Wayland) 사용(CH §81). r111 이미지는 사용자 결정대로 계속 Xubuntu(별도 지시 없으면). GNOME 이미지로 옮길 경우 가져올 것: gdm 사용자 pipewire 마스크, gsettings 터치패드·입력기 값, firefox snap 핀.

- §81 GNOME touchpad scroll-speed shim (b3g-scroll.so via gnome-shell user-unit drop-in, factor 0.4): GNOME-only, NOT for r111 (Xubuntu). Carry to a future GNOME image only after the user confirms it live; compile b3g-scroll.c in the chroot.

2026-09-27 17:50 갱신: 위 16:25 줄의 "r111 은 Xubuntu"는 16:40 사용자 결정으로 폐기 — r111 도 Ubuntu GNOME(R111-PLAN 맨 위 목록). 설치본 기본 부팅(book3go-chgled)은 그대로이고 msm.ko 는 /lib/modules/7.3.0-rc3-dirty/updates/msm/ 의 0016 판(99da5240)이 쓰인다. gdm 자동 로그인은 꺼짐(냉부팅 때 5초 뒤 세션이 스스로 닫히는 gdm 버릇). 스크롤 shim 은 꺼졌다.
- §81 scroll shim now USER-CONFIRMED (factor 0.4, drop-in at org.gnome.Shell@.service.d) + Chrome .desktop override; offered to the r111 builder. Applies only if the image ships GNOME.
- §87 BT sink auto-default (usr/share/wireplumber/scripts/book3go-bt-autoswitch.lua + etc/wireplumber/wireplumber.conf.d/53-book3go-bt-autoswitch.conf): USER-CONFIRMED; sent to r111 builder for the late step (main approved). Scripts must NOT go in /etc/wireplumber/scripts.

## r141 (2026-10-27, CHANGES §135, plan notes/r141-exec-plan.md)

| # | 항목 | 설치본(노트북) | 이미지 반영 | 위치 |
|---|---|---|---|---|
| R141-1 | kbd-retrigger 매 부팅 실패 (udevadm 259 가 `id/vendor` 거부) | 도우미 + 유닛 교체, active | 소스에 반영됨 (r141) | fix_rootfs.sh 27 절 + 9r141, verify.sh r11_retrig, overlay r141-2026-10-27 |
| R141-2 | postupdate md5 불일치 2건 | 노트북 manifest 2줄 수정, rc 0 | 트리는 이미 맞음; overlay HiFi.conf 교체 | installed-overlay/usr/share/alsa/ucm2/... |
| R141-3 | crypto@1dfa000 때문에 interconnect sync_state 대기 | DTB 2.5 설치, 대기 사라짐 | 소스에 반영됨 (linux-dtb 2.5, casper DTB 는 rebuild_image 가 base DTS 로 빌드) | sc7280-samsung-galaxybook3go.dts, r141_dtb.sh |
| R141-4 | Wi-Fi MAC 이 부팅마다 바뀌는 펌웨어 값 | NM `wifi.cloned-mac-address=stable` | 소스에 반영됨 (기기별 값 없음) | 30-book3go-mac.conf |
| R141-5 | fq_codel 등 모듈 없음 (2a) | 47개 .ko updates/ (2b 설치 때 kernel/ 로 대체) | 커널 재빌드(2b)로 반영 | patches/config/r141a-modules.diffconfig |
| R141-6 | 커널 헤더 미설치 | headers deb 설치 | 커널 재빌드(2b) deb 로 반영 | r141_kinteg.sh |
| R141-7 | 부팅 시각이 6일 5시간 늦음 (RTCInfo 오프셋이 재부팅 후 유지 안 됨) | book3go-rtc-lag(apply/learn) + rtc-pm8xxx initramfs, 두 번 연속 부팅에서 시각 정상 | 소스에 반영됨 (학습값은 기기에서 첫 NTP 뒤 생김) | overlay r141-2026-10-27, 9r141 |
| R141-8 | clk/pd_ignore_unused 빼기 | 시험 항목 부팅됨, 전력 이득 없음, DP 링크 훈련 오류 4건 | 기본값 유지, 시험 항목 + 15분 가드만 | grub-42_book3go, book3go-noclkig-guard |
| R141-9 | Type-C partner DP altmode sysfs (s2mm006 v3.1) | v3.1 설치(로드 정상), DP 기기 없어서 altmode 등록 미확인 | **이미지는 v3.0 유지** (노트북 확인 뒤) | kernel-modules/s2mm006-v3.1 |
| R141-10 | 2b 커널 (AppArmor/Landlock/BPF LSM, ftrace/kprobes, BTF, MODVERSIONS 등) | (2b 절 참조) | 커널 재빌드 | r141_kbuild_b.sh, r141b-vmlinux.diffconfig |
| R141-11 | 옛 43_book3go_test(rc3) | 노트북·트리엔 이미 없음 | overlay 사본을 evidence/r141/retired 로 옮김 | — |
| R141-12 | AppArmor (2b 커널) | complain·enforce 시험 정상 (2026-10-28). 처음엔 꺼짐으로 결정했다가 **같은 날 사용자 결정으로 켬(enforce), §138** | apparmor=0 유지 (10-book3go.cfg, live grub.cfg). 켜려면 apparmor=0 줄 삭제 + update-grub | CHANGES §136, §137 |
| R141-13 | s2mm006 v3.1 (partner DP altmode) | DP 모니터로 확인 (svid ff01, DP 144Hz 정상) | r142 이미지에 반영 | overlay s2mm006-v3.1-2026-10-28, fix_rootfs 9r142 |
| R141-14 | 로그인 화면 자동 절전 (원격 재부팅 뒤 15분) | 임시 설정 → 2026-10-28 07:55 제거 | 이미지 반영 안 함 | CHANGES §136, §137 |
| R142-1 | 보안 전부 켬 (AppArmor enforce, Landlock/Yama/BPF, lockdown=integrity, 모듈 서명) | 노트북 적용·확인 | r142 반영 | CHANGES §138 |
| R142-2 | ZEUSLAP EDID 바꿔치기 제거 (자기 EDID 로 144Hz) | 노트북 적용·확인 | r142 반영 | evidence/r142/retired-dp-edid-rb |
| R142-3 | 로그인 화면 모니터 설정 동기화 (book3go-monitors-sync) | 노트북 확인 | r142 반영 | overlay r142-security-2026-10-28 |
| OPEN | 최대 절전(hibernate) | 보류 (사용자 결정): lockdown 이 막음, swap 3.2G < RAM, resume= 없음, 원격프로세서 미시험 | 미반영 | CHANGES §138 |
| OPEN | 밖에서 깨어나지 않음 (s2idle 추정) | 노트북 복귀 후 journal -b -1 조사 | — | CHANGES §138 |

## r143 후보 (2026-10-28 밤, CHANGES §143)

| # | 항목 | 설치본(노트북) | 이미지 반영 | 위치 |
|---|---|---|---|---|
| R143-1 | DP 4레인 (DT data-lanes 0123 + HBR3, linux-dtb 2.6) | 일회성 항목 book3go-dp4 만. **훈련 실패** (레인 순서 조사 중) | 반영 안 함 (훈련 성공 전) | r143dp_dtb.sh, typec dts |
| R143-2 | msm_dp Type-C 레인 예산 (patch 0024) | 설치 (b704330e, BTF 재생성) | 커널 재빌드 때 반영 후보 | patches/0024 |
| R143-3 | qmp-combo 보류 전환 + DP 전용 시 USB3 init 빠른 실패 (patch 0026) | 설치 (f3e415e7), rtcwake 5/5 | 커널 재빌드 때 반영 후보 | patches/0026, r143dp_qmp_build.sh |
| R143-4 | s2mm006 v3.6 (분리 후 재전송, 절전 중 폴링 정지, 핀 C 를 절전 동안 핀 D 로) | 시험 5/5 통과했으나 지금은 v3.2 로 되돌림 (모니터 PD 멈춤 원인 분리 전) | 노트북 재검증 후 | kernel-modules/s2mm006-v3.6 |
| R143-5 | s2mm006 v3.7 (+20 W 미만 PD 요청 안 함) | 빌드만 | 노트북 시험 후 | kernel-modules/s2mm006-v3.7 |
| R143-6 | book3go-dp-linkcheck (읽기 전용 DP 링크 기록) | 설치 | 반영 후보 | installed-overlay/dp-4lane-2026-10-28 |
| TEMP | 로그인 화면 자동 절전 끔 (원격 작업용) | 설치 (23:13) | **반영 안 함**, 세션 끝나면 제거 | CHANGES §143 |
| R143-7 | s2mm006 **v3.8** (v3.6 + PD 요청 제한: DP 모니터와 재협상 안 함, 20 W 미만 안 함) | **기본으로 설치 (00:1x)**, 일회성 3부팅+3절전 통과 (DP 는 모니터 대기로 미확인) | 이미지 후보 (v3.1 대체) | kernel-modules/s2mm006-v3.8 |
| R143-8 | msm patch 0027 (외부 DP 24 bpp 미만 모드 거부) | 빌드만 (afef007f) | 노트북 확인 후 | patches/0027 |
| R143-9 | 묶음 B 전원 모드 / dp-maxrate | 설치, power-modes 동작; dp-maxrate 는 사용자 로그인 후 확인 필요 | 확인 후 | §141 |
| R143-10 | 그립 센서 | 설치·probe: 3개 중 1개(SAR1) 응답 | 미반영 | §139 |
| TEMP | 로그인 화면 자동 절전 끔 | 00:27 **제거함** | 반영 안 함 | — |

## r144 후보 (2026-10-29, CHANGES §144)

| # | 항목 | 설치본(노트북) | 이미지 반영 | 위치 |
|---|---|---|---|---|
| R144-1 | s2mm006 **v3.9** (DP/PD 자동 복구 a..e, 매개변수 recover/recover_now/recover_sim/rec_*) | **빌드·서명만 (d8d88067)**, 노트북 미설치 (접속 정보 없음). 기본은 v3.8 유지 | 노트북 검증 후 v3.8 대체 | kernel-modules/s2mm006-v3.9, overlay s2mm006-v3.9-2026-10-29 |
| R144-2 | book3go-dp-recover 감시 서비스 (링크 훈련·커밋 실패 → recover_now=9, 로그 태그 book3go-dp-recover) | 미설치 | v3.9 와 함께 | overlay s2mm006-v3.9-2026-10-29/files |
| R144-3 | r144dp 노트북 실행 2026-10-29 (§147): v3.10 시험 설치만, sim 에서 DP 복구 미확인 (모니터 DP 미진입), **승격 안 함** | /var/lib/book3go-test, s2test 항목, dp-recover 서비스 설치됨 | 재시험 후 | CHANGES §147 |
| R149-1 | NM WireGuard `book3go-vpn` autoconnect=true, permissions 제거, keepalive 25 (§149) | 적용·재부팅 검증 | 이미지에는 키 없이 템플릿만(비밀 제외) | CHANGES §149 |
| R149-2 | office1440: msm 0027/0028 + qmp-combo 0029 기본 승격, office-dp 테스트 서비스/udev, grub 46_book3go_office1440 one-shot | 설치·기본 initrd 승격 (2026-10-29 05:55) | 다음 이미지 커널 모듈에 반영 | overlay office-1440p144-2026-10-29, CHANGES §149 |
| R153-1 | s2mm006 **v3.12** (c91dc8f8) 기본 승격, book3go-s2-verify 설치, src-test 파일 설치(enable 파일 없음) (§153) | 2026-10-29 06:07 기본(rootfs updates/), initrd 변경 없음. DP는 미확인 | 다음 이미지 updates/ 에 v3.12 | overlay s2mm006-v3.12-src-power-2026-10-29, CHANGES §153 |
| R154-1 | journald 200M drop-in, / noatime, 타이머 5개 비활성, apt-daily-upgrade AC 전용, IRQ 분산 스크립트+service+timer (§154) | 2026-10-29 적용, 재부팅 후 유지 확인(noatime·journald) | 이미지 rootfs 에 동일 파일·fstab·timer 비활성 반영 | overlay perf-tune-2026-10-29, CHANGES §154 |
| R156-1 | 커널 **7.3.0-dirty-r154** (RCU_LAZY + NOCB all + TEO, menu 기본), /boot/r154/ + /lib/modules/7.3.0-dirty-r154 (updates/ 22개 재빌드·서명), grub 47_book3go_r154 (§156) | 2026-10-29 08:34 1회 부팅 검증, 08:48 기본 승격 (재부팅 전) | 이미지 커널을 linux-image/headers-7.3.0-dirty-r154 deb 로 교체 + updates/ 를 kernel-builds/r154/updates 로; 42_book3go 는 vmlinuz-7.3.0-dirty-r154 를 자동으로 고른다 | kernel-builds/r154, CHANGES §156 |
