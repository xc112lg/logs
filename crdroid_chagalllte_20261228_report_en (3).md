# crDroid 13.2 (Android 17) SM-T805 `chagalllte` — 2026-12-28 firmware report

**Report date:** 2026-12-28  
**Device:** Samsung Galaxy Tab S 10.5 SM-T805 (`chagalllte`), Exynos 5420, 32-bit ARM  
**Firmware ZIP:** `crDroidAndroid-17.0-20261228-chagalllte-v13.2.zip`  
**ZIP size:** 947,445,858 bytes  
**ZIP SHA-256:** `b273262a7787177cf71450e701a0b3f6840d6b512f3c0c1044f736a04d0a8feb`  
**Build date:** `Mon Dec 28 01:01:54 UTC 2026` (`ro.build.date.utc=1798419714`)  
**Build identity:** `LineageOS 24 - Revived by eightscrow (CP2A.260605.016 user)`, Android 17 (SDK 37)  
**Build type:** `user` — `ro.secure=1`, `ro.debuggable=0`  
**Kernel:** `3.4.113-revived-g6b48d0ff-dirty` (from tombstone headers)  
**Stock vendor fingerprint:** `samsung/chagallltezh/chagalllte:6.0.1/MMB29K/T805ZHU1CQB1:user/release-keys`

> This is a **new standalone report** for the 2026-12-28 firmware. The earlier 2026-12-27 report and bundle are not modified by this document. Where this report refers to the 2026-12-27 build, that is historical context from previously saved evidence.

## 1. Executive summary

1. **The 2026-12-28 build is installed and verified on the device, but it did not reach a usable Android boot.** It entered a userspace crash loop and was subsequently restarted into TWRP.
2. **The crash loop is visible in the kernel log from the first `exited 4 times before boot completed` threshold message at 76.10 s through 589.96 s.** By the end of the captured log, init had emitted **1,102** such messages covering **14 services**.
3. **No kernel panic was captured.** `/proc/last_kmsg` contains no `Kernel panic`, `Attempted to kill init`, or `InitFatalReboot`. The log ends with `No errors detected` and `Last reset was reset (RST_STAT=0x100)` (the reset to TWRP).
4. **Thirteen non-empty tombstones were captured**, all from three repeating processes:
   - `android.hardware.gnss@1.0-service.universal5420`: SIGABRT from `Scudo ERROR: misaligned pointer when deallocating ...` or `stack corruption detected (-fstack-protector)`.
   - `netd`: SIGSEGV / null pointer dereference, top frame in `libnetd_resolv.so` (`quiche::h3::Connection::process_readable_stream`), with an invalid-looking next return address.
   - `android.hardware.wifi-service`: SIGABRT / `stack corruption detected`, top frame in `libwifi-hal.so` (`RttCommand::createSetupRequest`).
   The three victims crash in lockstep roughly every 5 seconds, with process uptimes mostly 0–1 s.
5. **There is no Android logcat for this boot.** Because `/data` was formatted, the earlier 2026-12-27 tombstones and dropbox files are gone; the evidence in this bundle was produced after formatting by the installed 2026-12-28 build. Consequently, whether the earlier Codec2/ION sequence occurred before the 2026-12-28 crash-loop onset is **not observed here** and must not be assumed.
6. **The most defensible description of the 2026-12-28 failure is:** early boot enters a multi-service userspace crash loop with repeated stack-canary, allocator, and null-dereference failures in unrelated native processes, without a kernel panic in the captured window. The root cause is not established by these artifacts.

## 2. Build verification

### 2.1 Firmware ZIP

- File: `crDroidAndroid-17.0-20261228-chagalllte-v13.2.zip` (in host `Downloads`).
- Size: **947,445,858 bytes**; SHA-256: `b273262a7787177cf71450e701a0b3f6840d6b512f3c0c1044f736a04d0a8feb`.
- ZIP contains 12 top-level entries, including:
  - `system.new.dat.br` — 926,108,274 bytes
  - `boot.img` — 6,068,240 bytes
  - `recovery.img` — 14,174,224 bytes
  - `system.transfer.list` — 10,880 bytes
  - `META-INF/com/android/metadata` and `metadata.pb`
- `META-INF/com/android/metadata` reports:
  - `post-timestamp=1798419714`
  - `post-build-incremental=1798419714`
  - `post-sdk-level=37`
  - `post-security-patch-level=2026-12-01`
  - `pre-device=chagalllte`
  - `ota-type=BLOCK`

### 2.2 Installed system (read-only from TWRP)

The system partition (`/dev/block/bootdevice/by-name/SYSTEM`, `mmcblk0p18`) was mounted read-only from TWRP and its `system/build.prop` was read. Key properties:

| Property | Value |
|---|---|
| `ro.build.date` | `Mon Dec 28 01:01:54 UTC 2026` |
| `ro.build.date.utc` | `1798419714` |
| `ro.build.display.id` | `LineageOS 24 - Revived by eightscrow (CP2A.260605.016 user)` |
| `ro.build.version.release` | `17` |
| `ro.build.version.sdk` | `37` |
| `ro.build.type` | **`user`** |
| `ro.secure` | **`1`** |
| `ro.debuggable` | **`0`** |
| `ro.hw_timeout_multiplier` | `10` |
| `ro.build.fingerprint` | `samsung/chagallltezh/chagalllte:6.0.1/MMB29K/T805ZHU1CQB1:user/release-keys` |

The ZIP metadata timestamp matches the installed build date. The installed build is therefore confirmed as the 2026-12-28 build.

**Change vs 2026-12-27 build:** the 2026-12-27 build was `eng` (`ro.secure=0`, `ro.debuggable=1`); the 2026-12-28 build is `user` (`ro.secure=1`, `ro.debuggable=0`). No claim is made here that this change caused the failure.

**UI audio files:** `/system/product/media/audio/ui` contains **25 `.ogg` files** and **0 `.ogg.disabled` files**. The earlier rename workaround is not present.

### 2.3 Device state in TWRP

- TWRP snapshot 1: `Mon Dec 28 07:53:23 GMT 2026`, kernel uptime `94.14 s`.
- TWRP snapshot 2: `Mon Dec 28 08:01:04 GMT 2026`, uptime `555.56 s`; battery capacity **100%**, health **Good**, status `Discharging`, voltage **4,243,000 µV**, temperature **28.8 °C**, `sec-charger/current_now=475 mA`.
- TWRP snapshot 3 (re-check): `Mon Dec 28 08:17:22 GMT 2026`, uptime `1,533.48 s`; battery capacity **100%**, status `Discharging`, voltage **4,281,000 µV**, temperature **27.5 °C**, `sec-charger/current_now=475 mA`. No new tombstone timestamps or new files had appeared since the initial pull.
- No flashing, wiping, or reboot was performed during this evidence collection. Only read-only inspection/pulls were used.

## 3. Evidence provenance and limitations

- The device is fitted with the 2026-12-28 build and was in TWRP when this evidence was collected on 2026-12-28.
- **`/data` had been formatted before this collection.** Therefore:
  - Tombstones and dropbox data from the earlier 2026-12-27 controlled boot are lost and cannot be recovered from `/data`.
  - `/proc/last_kmsg` survived in kernel memory across the reset to TWRP and was pulled successfully (250,663 bytes, 1,731 lines).
  - `/data/tombstones` contains fresh files timestamped **2026-12-28 07:50:46–07:51:06 UTC**, while TWRP dropbox contained only four tiny `storage_trim` entries from ~07:42 UTC. No Android `logcat` or `system_server` crash dump was persisted or captured for the 2026-12-28 boot.
- The kernel log uses monotonic timestamps only and has no wall-clock timestamps. A wall-clock approximation can be derived from TWRP uptime, but it is approximate:
  - TWRP snapshot at 07:53:23 with uptime 94.14 s places TWRP start at about **07:51:49 UTC**.
  - `last_kmsg` ends at **589.962 s**, so the failed Android boot likely started around **07:42:00 UTC**.
  - The first `exited 4 times` threshold at 76.10 s therefore corresponds to about **07:43:16 UTC**.
  These wall-clock values are derived, not directly logged by the kernel.
- Absence of strings such as `vorbis`, `raw.decoder`, `failed config`, or `ion ioctl` from `last_kmsg` is **not evidence that those userspace events did not happen**: this kernel log does not contain userspace logcat. Those events can only be confirmed or excluded with an Android logcat capture.

## 4. Kernel log findings (`/proc/last_kmsg`)

**File:** `evidence/last_kmsg_20261228.txt` (250,663 bytes, 1,731 lines; selected excerpts in `evidence/last_kmsg_key_excerpt.txt`).

### 4.1 General checks

| Check | Count / result |
|---|---|
| `Kernel panic` | 0 |
| `Attempted to kill init` | 0 |
| `InitFatalReboot` | 0 |
| `binder_alloc_buf, no vma` | 0 |
| `exited 4 times before boot completed` | **1,102** |
| `SELinux` / incorrect-label service messages | 2 |
| End of log | `No errors detected`; `Last reset was reset (RST_STAT=0x100)` |

The reset status is consistent with the device being restarted into TWRP; no kernel panic was recorded in this log.

### 4.2 Start of the crash loop

The first init threshold message is at **76.101793 s**:

- `76.101793`: `init: process with updatable components 'vendor.hwcomposer-2-1' exited 4 times before boot completed`
- `76.113917`: `apexd: Native process 'vendor.hwcomposer-2-1' is crashing. Attempting a revert`
- `76.124543`: `apexd: Revert failed : Revert requested, when there are no active sessions.`
- `76.135798`: `media.swcodec` exited 4 times before boot completed
- `78.332344`: `vendor.gnss_service` exited 4 times
- `78.357269`: `vendor.health-default` exited 4 times
- `78.383544`: `vendor.radio-1-4-legacy` exited 4 times
- `78.397596`: `vendor.wifi_hal_legacy` exited 4 times
- `81.401800`: `surfaceflinger` exited 4 times

Because the message is emitted when init reaches its fourth exit, repeated crashes had already begun before 76.10 s; the exact first crash time is not recorded in this log.

Additional kernel log observations before the threshold messages:

- `55–60 s`: repeated `init: Control message: Could not find 'android.hardware.radio@1.0::IRadio/slot1' for ctl.interface_start from pid: 3130 (/system/system_ext/bin/hwservicemanager)`.
- `16.185 s` and `17.228 s`: two init service-start messages citing incorrect SELinux labels / no domain transition for `mobicore` (`/vendor/bin/mcDriverDaemon`) and `matlog_dmesg` (`/system_ext/bin/matlog_dmesg`). Their causal relevance is not established.

### 4.3 Full crash-loop counts to 589.962 s

| Service | `exited 4 times` count |
|---|---:|
| `vendor.health-default` | 103 |
| `vendor.radio-1-4-legacy` | 103 |
| `vendor.wifi_hal_legacy` | 103 |
| `vendor.hwcomposer-2-1` | 103 |
| `media.swcodec` | 103 |
| `vendor.gnss_service` | 103 |
| `gpsd` | 102 |
| `zygote` | 102 |
| `audioserver` | 102 |
| `media` | 50 |
| `cameraserver` | 43 |
| `surfaceflinger` | 41 |
| `netd` | 34 |
| `vendor.audio-hal` | 10 |
| **Total** | **1,102** |

No process reached `sys.boot_completed`; the crash loop continued until the reset into TWRP.

## 5. Tombstones

**Location:** `evidence/tombstones/` (32 slots `tombstone_00` … `tombstone_31`, each with a `.pb` companion; summary in `evidence/tombstones_summary.txt`).

- **13 non-empty** tombstone pairs, all timestamped **2026-12-28 07:50:46.255–07:51:06.269 UTC**.
- **19 empty** slots (`tombstone_12`–`tombstone_30`, both plain and `.pb` are zero bytes).
- The tombstones are late in the crash loop: if the derived boot start (~07:42:00 UTC) is correct, they occurred roughly 8–9 minutes into the boot, shortly before the reset to TWRP. They are therefore not the first crashes of the boot.
- All non-empty tombstones report:
  - `crDroid Version: '13.2'`
  - `Kernel Release: '3.4.113-revived-g6b48d0ff-dirty'`
  - ABI `arm`
  - process uptime `0s` or `1s` (they crash almost immediately after restart).

### 5.1 Non-empty tombstone sequence

| Slot | Timestamp (UTC) | Process | Signal / abort message |
|---|---|---|---|
| `tombstone_31` | 07:50:46.255617720 | `android.hardware.wifi-service` | SIGABRT — `stack corruption detected (-fstack-protector)` |
| `tombstone_00` | 07:50:51.041338452 | `android.hardware.gnss@1.0-service.universal5420` | SIGABRT — `Scudo ERROR: misaligned pointer when deallocating address 0xb2157312` |
| `tombstone_01` | 07:50:51.187709133 | `netd` | SIGSEGV `SEGV_MAPERR` — read from `0x0000000a`, null pointer dereference |
| `tombstone_02` | 07:50:51.250993389 | `android.hardware.wifi-service` | SIGABRT — `stack corruption detected (-fstack-protector)` |
| `tombstone_03` | 07:50:56.057320205 | `android.hardware.gnss@1.0-service.universal5420` | SIGABRT — `Scudo ERROR: misaligned pointer when deallocating address 0xa9b82312` |
| `tombstone_04` | 07:50:56.205208095 | `netd` | SIGSEGV `SEGV_MAPERR` — read from `0x0000000a`, null pointer dereference |
| `tombstone_05` | 07:50:56.264483560 | `android.hardware.wifi-service` | SIGABRT — `stack corruption detected (-fstack-protector)` |
| `tombstone_06` | 07:51:01.057848625 | `android.hardware.gnss@1.0-service.universal5420` | SIGABRT — `stack corruption detected (-fstack-protector)` |
| `tombstone_07` | 07:51:01.210633307 | `netd` | SIGSEGV `SEGV_MAPERR` — read from `0x0000000a`, null pointer dereference |
| `tombstone_08` | 07:51:01.269663438 | `android.hardware.wifi-service` | SIGABRT — `stack corruption detected (-fstack-protector)` |
| `tombstone_09` | 07:51:06.054065752 | `android.hardware.gnss@1.0-service.universal5420` | SIGABRT — `stack corruption detected (-fstack-protector)` |
| `tombstone_10` | 07:51:06.213225308 | `netd` | SIGSEGV `SEGV_MAPERR` — read from `0x0000000a`, null pointer dereference |
| `tombstone_11` | 07:51:06.268764731 | `android.hardware.wifi-service` | SIGABRT — `stack corruption detected (-fstack-protector)` |

The three processes form a repeating 5-second cadence:
`07:50:51` → `07:50:56` → `07:51:01` → `07:51:06`, with `tombstone_31` at `07:50:46` as the preceding captured cycle. Only these three victims produced non-empty tombstones; why the other crash-looping services did not leave complete tombstones is not established from this data.

### 5.2 Top frames and interpretation limits

- **gnss (`tombstone_00`, `03`) — Scudo misaligned pointer:**
  - `abort` → `scudo::die` → `scudo::reportRawError` → `scudo::reportMisalignedPointer` → `scudo::Allocator<...>::deallocate` → `scudo_free`
  - caller: `android::hardware::details::return_status::~return_status()` in `/system/vendor/lib/libhidlbase.so`
  - caller: `android::hardware::gnss::V1_0::BsGnssDebug::unlinkToDeath(...)` in `/system/vendor/lib/android.hardware.gnss@1.0.so`
- **gnss (`tombstone_06`, `09`) — stack canary:**
  - `abort` → `__stack_chk_fail`
- **wifi-service (`tombstone_31`, `02`, `05`, `08`, `11`) — stack canary:**
  - `abort` → `__stack_chk_fail` → `RttCommand::createSetupRequest(WifiRequest&)+850` in `/system/vendor/lib/libwifi-hal.so`
- **netd (`tombstone_01`, `04`, `07`, `10`) — SIGSEGV:**
  - fault address `0x0000000a` (read), cause `null pointer dereference`
  - frame `#00`: `libnetd_resolv.so` — `<quiche::h3::Connection>::process_readable_stream+5456`
  - next frame is listed as `<unknown>` at `0x65747379`

The gnss and wifi aborts explicitly describe allocator/stack corruption, and the netd crash has a null dereference with an unknown-looking next frame. These are concrete memory-integrity symptoms in three different native processes, but the tombstones alone do not identify the corrupting agent.

## 6. Comparison with the 2026-12-27 build (historical context only)

| Aspect | 2026-12-27 build | 2026-12-28 build |
|---|---|---|
| Build date | `Sun Dec 27 12:03:59 UTC 2026` | `Mon Dec 28 01:01:54 UTC 2026` |
| Build type / security | `eng`, `ro.secure=0`, `ro.debuggable=1` | **`user`**, `ro.secure=1`, `ro.debuggable=0` |
| ZIP | 979,324,608 bytes; different `boot.img`, `recovery.img`, system image vs Dec 23 | 947,445,858 bytes; different sizes from Dec 27 ZIP |
| UI audio files | 25 active `.ogg`, 0 disabled | 25 active `.ogg`, 0 disabled |
| Evidence available | Persisted TWRP pull from manual boot + controlled boot with full logcat | Kernel log + tombstones only; no Android logcat |
| Observed failure | Codec2 `c2.android.raw.decoder` ×2 → `failed config` → ION ioctl EINVAL → composer/system_server/surfaceflinger SIGSEGV → wider crash wave (controlled boot); manual boot showed init restart loop without kernel panic | Init crash loop for 14 services; repeating SIGABRT/SIGSEGV in gnss, netd, wifi-service; **no kernel panic** |
| Kernel panic | Not seen in manual `last_kmsg`; controlled-boot postmortem unavailable | Not seen; log ends with manual reset `RST_STAT=0x100` |

**What can be said:**
- Both builds fail to reach a usable boot and both show userspace crash waves without a confirmed kernel panic in the captured logs.
- The 2026-12-28 build adds explicit evidence of stack corruption, a Scudo misaligned-free abort, and a null-pointer crash across unrelated native services, repeating until reset.

**What cannot be said from this data:**
- The 2026-12-28 evidence does **not** show `c2.android.raw.decoder`, `c2.android.vorbis.decoder`, `failed config`, or `ion ioctl c0044901`, because no userspace logcat was captured.
- It is therefore **unproven** whether the Codec2/ION sequence seen on 2026-12-27 is still the initiating event, whether the 2026-12-28 failure has the same root cause, or whether the `eng`→`user` build change altered the failure mode.

## 7. Proven observations vs hypotheses

### Proven from the collected artifacts

1. The `crDroidAndroid-17.0-20261228-chagalllte-v13.2.zip` package (SHA-256 above) matches the installed 2026-12-28 01:01:54 UTC build (`user`, SDK 37, `ro.hw_timeout_multiplier=10`).
2. The 2026-12-28 build did not complete boot: the kernel log records 1,102 init `exited 4 times before boot completed` messages across 14 services, starting at 76.10 s and continuing to 589.96 s.
3. No kernel panic or `Attempted to kill init` is present in the captured kernel log; it ends with `No errors detected` and a normal reset status that matches the restart to TWRP.
4. During the boot, gnss, netd, and wifi-service repeatedly died with SIGABRT (Scudo misaligned pointer and/or stack-canary failure) or SIGSEGV (null dereference); 13 non-empty tombstones document four consecutive 5-second crash cycles.
5. The previous 25-OGG rename workaround is absent on this build; all 25 UI files are active `.ogg`.
6. The earlier 2026-12-27 controlled-boot tombstones/dropbox were destroyed by formatting `/data`; they cannot be recovered from the device.

### Hypotheses / not proven

- **Memory corruption is a leading description, not an established root cause.** The stack-canary failures, Scudo misaligned-free aborts, null dereference, and unknown return address are consistent with heap/stack corruption or an ABI/binary mismatch affecting native processes, but the source of corruption is unknown.
- **Relationship to the 2026-12-27 Codec2/ION observation is unknown.** It is plausible both builds share a memory-integrity bug, but no logcat from the 2026-12-28 boot proves whether Codec2/ION was involved at all.
- **`eng`→`user` change:** the build type and `ro.secure`/`ro.debuggable` values changed, but whether this influences the crash loop is unproven.
- **Why only gnss, netd, and wifi-service produced non-empty tombstones** while 11 other services also show `exited 4 times` is unexplained. Possible factors include crash-dump completion/timeouts or different crash mechanisms; not verified.
- **Whether the reset to TWRP was manual or automatic** is not documented by the captured log; the `RST_STAT=0x100` footer only records the reset type seen by the kernel. The device was found in TWRP when collection began.

## 8. Suggested next steps for the ROM developer

1. **Get an Android logcat from the 2026-12-28 build around the onset of the crash loop.** Because the 2026-12-28 build is `user` (`ro.debuggable=0`), confirm whether `adb logcat` or a persistent `logd`/pstore capture is available before the crash wave begins. The kernel log alone cannot confirm or exclude a Codec2/ION precursor.
2. **Inspect the three repeating crash sites:**
   - `libwifi-hal.so` `RttCommand::createSetupRequest(WifiRequest&)+850` stack-canary failure;
   - gnss HIDL `BsGnssDebug::unlinkToDeath` → `return_status` destructor → Scudo misaligned free;
   - `libnetd_resolv.so` `quiche::h3::Connection::process_readable_stream` null deref with an `0x65747379` return address.
3. **Check for cross-process memory corruption** rather than treating the three services as independent bugs: compare 2026-12-27 vs 2026-12-28 binaries/libraries, compiler flags/ABI, linker/ASLR/RELRO behavior, and any boot-time service restarts or HIDL death-recipient storms.
4. **Verify whether switching the build from `eng` to `user` changed the failure signature** (optimizations, `ro.debuggable`, `ro.secure`, logd behavior, crash_dump behavior, or init restart handling). This is a difference to test, not a proven cause.
5. If more device-side data is required without another full Android boot, use TWRP to pull any remaining artifacts before formatting `/data`, and keep `/proc/last_kmsg` retrieval in the workflow.

## 9. Artifact index

All paths are relative to the bundle root (`crdroid_dev_bundle_2026-12-28/`):

- `REPORT_2026-12-28.md` — this report.
- `README.md` — short bundle overview.
- `01_evidence/build_verification/build.prop` — installed 2026-12-28 `system/build.prop` pulled read-only from TWRP.
- `01_evidence/build_verification/ui_audio_ls.txt` — listing of `/system/product/media/audio/ui` (25 `.ogg`, 0 `.ogg.disabled`).
- `01_evidence/build_verification/device_state_twrp.txt` — TWRP date/uptime and battery/charger snapshot.
- `01_evidence/build_verification/zip_verification.txt` — firmware ZIP size, SHA-256, entry list, and OTA metadata.
- `01_evidence/last_kmsg_20261228.txt` — full 250,663-byte `/proc/last_kmsg` from the 2026-12-28 boot.
- `01_evidence/last_kmsg_key_excerpt.txt` — verbatim excerpt: first crash-loop entries, SELinux lines, tail.
- `01_evidence/tombstones/tombstone_00` … `tombstone_31` and `.pb` companions — full TWRP pull (13 non-empty, 19 zero-length slots).
- `01_evidence/tombstones_summary.txt` — one-line extract per tombstone slot.
- `MANIFEST.txt`, `SHA256SUMS.txt` — bundle file listing and checksums.
