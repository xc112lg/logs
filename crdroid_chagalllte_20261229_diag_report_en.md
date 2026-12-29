# crDroid 13.2 (Android 17) SM-T805 `chagalllte` — diagnostic boot test of the 2026-12-28 20:45 UTC rebuild with early ADB/logcat capture

**Report date:** 2026-12-29 (diagnostic test at ~11:17–11:21 UTC)  
**Device:** Samsung Galaxy Tab S 10.5 SM-T805 (`chagalllte`), Exynos 5420, 32-bit ARM  
**Tested build:** `crDroidAndroid-17.0-20261228-chagalllte-v13.2 (1).zip` (same build as the earlier 2026-12-29 test)  
**ZIP size:** 954,281,369 bytes  
**ZIP SHA-256:** `5b36f839f0c2ae0ca8933f5bddb8513424f0236011b29b608c9912c9edfe816d`  
**Build date:** `Mon Dec 28 20:45:23 UTC 2026` (`ro.build.date.utc=1798490723`)  
**Original active props:** `ro.build.type=user`, `ro.secure=1`, `ro.debuggable=0`, `ro.adb.secure=1`  
**Kernel:** `3.4.113-revived-g6b48d0ff-dirty`  
**Temporary change:** `system/build.prop` edited only to force early ADB/logcat capture, then restored to its original SHA-256. No ROM binaries were changed.

> This is a **new standalone diagnostic report** for the same 2026-12-28 20:45 UTC rebuild. It supplements, but does not replace or modify, `REPORT_2026-12-29.md` or the earlier 27/28 reports and bundles.

## 1. Executive summary

1. **Early ADB/logcat capture succeeded.** With `persist.sys.usb.config=adb` added to `system/build.prop` and the host public key preloaded in `/data/misc/adb/adb_keys`, Android ADB connected at **2026-12-29 11:18:01 UTC**, about 12 seconds after kernel boot start. The result is the first full early userspace logcat for this build: **14,508 lines / 1,866,198 bytes**, spanning from 11:17:53 to 11:18:24 UTC, plus a 4,264-line `logcat -d` snapshot.
2. **The build still does not boot, but the failure is now directly visible in userspace.** At **11:18:23.864–11:18:24.011 UTC**, a rapid crash wave hits multiple unrelated processes (composer, bootanimation, `system_server`, power HAL, sensors HAL, systemui).
3. **The 2026-12-27 Codec2/raw-decoder pattern appears again immediately before the crash.** At **11:18:23.759 and 11:18:23.766**, two `system_server` threads (3934 and 3935, thread name `NDK MediaCodec_`) both allocate **`c2.android.raw.decoder`**. At 23.860/23.865 they create input/output block pools with allocatorID 16; at 23.866 a SELinux denial logs `ioctl` in the `NDK MediaCodec_` thread; at **11:18:23.874** thread 3934 crashes with SIGSEGV (`fault addr 0xf`), taking down `system_server` (pid 3657). The literal string `failed config` is **not** present in this capture.
4. **`init` itself receives SIGSEGV and reboots the device to recovery.** `/proc/last_kmsg` records `InitFatalReboot: signal 11` at kernel **33.673702 s**, then `Restarting system with command 'recovery'` at **34.460029 s** and `sec_reboot (104, recovery)`. This is why the tablet returned to TWRP automatically, without manual key presses.
5. **The temporary `build.prop` ro.* edits did not become active.** `/system/product/etc/build.prop` sets `ro.build.type=user`, and `/system/system_ext/etc/build.prop` sets `ro.adb.secure=1`; init logcat shows it overriding `userdebug`→`user` and `0`→`1` during property loading. Only `persist.sys.usb.config=adb` from the edited file became active. That was sufficient, together with the preloaded ADB key, to capture logcat on the `user` build.
6. **`system/build.prop` was restored afterward.** The restored file matches the original SHA-256 `ce0324f66be2bec500f112f4ce5817fe391b24bcf9db439099e411a57856ac8e`. Product and system_ext prop files were never modified.

## 2. Diagnostic modification and what actually took effect

### 2.1 Original vs modified `system/build.prop`

| Item | Value |
|---|---|
| Original `system/build.prop` SHA-256 | `ce0324f66be2bec500f112f4ce5817fe391b24bcf9db439099e411a57856ac8e` |
| Diagnostic modified SHA-256 | `aa2f7eac52f754f3a3a96e6915b39a75b706cd73d0360cc3d2e3d887a1e7c899` |
| Restored SHA-256 (verified read-only) | `ce0324f66be2bec500f112f4ce5817fe391b24bcf9db439099e411a57856ac8e` |

Changes made only in the diagnostic copy:

- `ro.build.type=user` → `ro.build.type=userdebug`
- `ro.secure=1` → `ro.secure=0`
- `ro.debuggable=0` → `ro.debuggable=1`
- `ro.force.debuggable=0` → `ro.force.debuggable=1`
- `ro.adb.secure=1` → `ro.adb.secure=0`
- appended `persist.sys.usb.config=adb`

### 2.2 Why active `ro.*` props remained `user`

Active properties from the `getprop` snapshot at 11:18:04 UTC (uptime 14.45 s):

```
[persist.sys.usb.config]: [adb]
[ro.adb.secure]: [1]
[ro.build.type]: [user]
[ro.debuggable]: [0]
[ro.secure]: [1]
```

Cause shown by init logcat and by the prop files themselves:

- `/system/product/etc/build.prop` contains `ro.build.type=user`.
- `/system/system_ext/etc/build.prop` contains `ro.adb.secure=1`.
- Init logcat during property loading:
  - `init: Overriding previous property 'ro.adb.secure':'0' with new value '1'`
  - `init: Overriding previous property 'ro.build.type':'userdebug' with new value 'user'`
  - `init: Property 'ro.debuggable' set successfully to '0'`
  - `init: Property 'ro.adb.secure' set successfully to '1'`

The exact property file responsible for the final `ro.debuggable=0`/`ro.secure=1` values was not isolated beyond the init log lines above.

**Practical result:** `persist.sys.usb.config=adb` remained active, and with the host public key already in `/data/misc/adb/adb_keys`, `adbd` accepted the host and exposed ADB at 11:18:01 UTC despite `ro.adb.secure=1`/`ro.debuggable=0`. This means a future test can capture early logcat on this `user` build by enabling USB ADB configuration and preloading an authorized key, without modifying security-related `ro.*` properties.

### 2.3 Device-side leftovers from diagnostics

- `/data/misc/adb/adb_keys` was already present from the earlier 2026-12-29 attempt and remains in `/data`.
- `persist.sys.usb.config=adb` was persisted in `/data` and remains there as a runtime property.
- `system/build.prop` was restored to its original content and hash.
- No `/data` format was performed; tombstones/dropbox accumulated in `/data` were left intact.

## 3. Test timeline (UTC, host and device clocks agree to within ~1 s)

| Time (UTC) | Event |
|---|---|
| 11:17:40 | Host monitor `watch_newbuild.ps1` started (local 14:17:40, UTC+3). |
| 11:17:42 | `adb reboot` issued from TWRP. |
| ~11:17:49.5 | Kernel boot start inferred from device uptime (`14.45 s` at 11:18:04). |
| 11:17:53.526 | Earliest kernel/logcat line in captured stream. |
| 11:18:01 | ADB connected; monitor logged `FIRST_ANDROID_ADB at elapsed=21`, `CONNECT gen=1`. |
| 11:18:01–11:18:04 | Monitor started `adb logcat -b all` stream and captured `logcat -d`, `getprop`, `ps -A`, date/uptime snapshots. |
| 11:18:23.752 | Codec2 services reported: `software`, `__ApexCodecs__`. |
| 11:18:23.759 / 23.766 | `system_server` threads 3934 and 3935 allocate `c2.android.raw.decoder`. |
| 11:18:23.864–23.984 | Fatal-signal wave across composer, bootanimation, `system_server`, power HAL, sensors HAL. |
| 11:18:24.011 | `systemui` binder thread dies with SIGSEGV. |
| 11:18:24.6–24.9 | `crash_dump32`/`tombstoned` process some requests; stream ends at 11:18:24.851. |
| ~11:18:23.3–24.5 | `/proc/last_kmsg`: `InitFatalReboot: signal 11` at 33.673702 s; `Restarting system with command 'recovery'` at 34.460029 s. |
| 11:18:23 | Monitor logged `DISCONNECT state= elapsed=44`; ADB gone. |
| ~11:18:30 | TWRP started (by 11:19:12 TWRP uptime was 41.87 s). |
| 11:19–11:21 | Evidence pulled from TWRP; `system/build.prop` restored and verified. |

Battery/charger: before the test at 11:16–11:17 UTC the battery was 41%, `Discharging`, `sec-charger/status=Charging`, current 1000 mA. At 11:21:45 UTC in TWRP it was 42%, health `Good`, voltage 3,939,000 µV, temperature 33.2 °C, charger `Charging` at 1000 mA.

## 4. Userspace logcat findings

**Primary artifacts:**

- `01_evidence/logcat_stream_1_20261229_141801.txt` — 14,508 lines, 1,866,198 bytes, from first ADB connect until disconnect.
- `01_evidence/logcat_dump_1_20261229_141801.txt` — 4,264 lines, 550,872 bytes, snapshot at 11:18:01–11:18:04.
- `01_evidence/crash_sequence_excerpt.txt` — curated verbatim excerpts.

### 4.1 Codec2/raw-decoder activity immediately before the crash

At 11:18:23.752–23.874, `system_server` (pid 3657) logs:

```
12-29 11:18:23.752  3657  3931 I Codec2Client: Available Codec2 services: "software" "__ApexCodecs__"
12-29 11:18:23.753  3657  3930 W system_server: Failed to create client from default component store!
12-29 11:18:23.754  3657  3931 W system_server: Failed to create client from default component store!
12-29 11:18:23.759  3657  3934 D CCodec  : allocate(c2.android.raw.decoder)
12-29 11:18:23.766  3657  3935 D CCodec  : allocate(c2.android.raw.decoder)
12-29 11:18:23.773  3497  4041 D C2Store : Using ION
12-29 11:18:23.779  3657  3934 I CCodec  : Created component [c2.android.raw.decoder] for [c2.android.raw.decoder]
12-29 11:18:23.779  3657  3935 I CCodec  : Created component [c2.android.raw.decoder] for [c2.android.raw.decoder]
...
12-29 11:18:23.832  3657  3934 E system_server: Failed to query component interface for required system resources: 6
...
12-29 11:18:23.860  3657  3934 D CCodecBufferChannel: [c2.android.raw.decoder#651] Created input block pool with allocatorID 16 => poolID 18 - OK (0)
12-29 11:18:23.865  3657  3934 I CCodecBufferChannel: [c2.android.raw.decoder#651] Created output block pool with allocatorID 16 => poolID 20 - OK
12-29 11:18:23.865  3657  3934 D CCodecBufferChannel: [c2.android.raw.decoder#651] Configured output block pool ids 20 => OK
12-29 11:18:23.866  3934  3934 W system_server: type=1400 audit(0.0:168): avc:  denied  { ioctl } for  comm=4E444B204D65646961436F6465635F path="/system/framework/telephony-common.jar" dev="mmcblk0p18" ino=1520 ioctlcmd=4902 scontext=u:r:system_server:s0 tcontext=u:object_r:system_file:s0 tclass=file permissive=0
12-29 11:18:23.874  3657  3934 F libc    : Fatal signal 11 (SIGSEGV), code 1 (SEGV_MAPERR), fault addr 0xf in tid 3934 (NDK MediaCodec_), pid 3657 (system_server)
```

Observations:

- Two `NDK MediaCodec_` threads allocate the same software raw decoder almost simultaneously (7 ms apart), and both proceed through configuration in parallel.
- `media.swcodec` (pid 3497) logs `C2Store : Using ION` at 23.773.
- The system_server thread that faults at 23.874 (tid 3934) is the same thread that created the output block pool 9 ms earlier.
- The audit denial at 23.866 is chronologically between block-pool creation and the SIGSEGV. Its path string (`/system/framework/telephony-common.jar`) and `ioctlcmd=4902` are recorded verbatim; whether this denial is causal or an incidental artifact of the crashing thread is **not established**. Also note `permissive=0`.

### 4.2 Crash wave at 11:18:23.864–11:18:24.011

All fatal signals logged by `libc` in the stream:

| Time (UTC) | PID / TID | Process / thread | Signal / fault |
|---|---|---|---|
| 11:18:23.864 | 3401 / 3478 | `android.hardware.graphics.composer@2.1-service` (`rvice`) | SIGSEGV `SEGV_ACCERR`, fault `0xac2a9000` — trying to execute non-executable memory |
| 11:18:23.867 | 3571 / 3599 | `bootanimation` (`BootAnimation`) | SIGSEGV `SEGV_MAPERR`, fault `0xa00` — null pointer dereference |
| 11:18:23.874 | 3657 / 3934 | `system_server` (`NDK MediaCodec_`) | SIGSEGV `SEGV_MAPERR`, fault `0xf` |
| 11:18:23.974 | 3296 / 3435 | `android.hardware.power-service.lineage-libperfmgr` (`NodeLooperThrea`) | SIGABRT, `Abort message: 'stack corruption detected (-fstack-protector)'` |
| 11:18:23.984 | 3406 / 3442 | `android.hardware.sensors@1.0-service.exynos5420` (thread name empty in libc line) | SIGSEGV `SEGV_MAPERR`, fault `0x0` |
| 11:18:24.011 | 3929 / 4069 | `systemui` (`binder:3929_3`) | SIGSEGV `SEGV_ACCERR`, fault `0xaa39f000` — non-executable memory |

The full `F DEBUG` tombstones dumped into logcat before the reboot:

- **Composer** (pid 3401, tid 3478, signal 11 `SEGV_ACCERR`, fault `0xac2a9000`): top frame `#00 pc 00000000 /system/vendor/lib/libhwc2on1adapter.so (offset 0x13000)`, then `#01 handle_vsync_event(exynos5_hwc_composer_device_1_t*)+126` in `hwcomposer.exynos5.so`, `#02 hwc_vsync_thread(void*)+286`.
- **Power HAL** (pid 3296, tid 3435): SIGABRT `stack corruption detected (-fstack-protector)`; frames `abort+138`, `__stack_chk_fail+10`, `__futex_wait_ex`.
- **Bootanimation** (pid 3571, tid 3599): top frame `#00 pc 0003b000 /system/lib/libui.so (__cxx_global_var_init.33+32)`.
- **Systemui** crash_dump32 was requested at 24.778/24.779 (after its 24.011 SIGSEGV), but the stream ends at 24.851 before its tombstone is printed.
- **system_server** crash_dump32 was requested at 24.662 (`enqueueing crash request for pid 3934`), but no complete tombstone appears before the stream ends and the device reboots.

Process name for PID 3406 was matched from the 11:18:03 `ps -A` snapshot (`android.hardware.sensors@1.0-service.exynos5420`).

### 4.3 Other userspace observations (not proven causal)

- Codec2 services started at 11:18:23.752–23.779 with `Failed to create client from default component store!` twice.
- Earlier boot logs contain expected legacy-device gaps: missing BPF maps (`nativeBpfFdGet failed: ENOSYS`), missing USB gadget HAL, missing radio HIDL service (`android.hardware.radio@1.0::IRadio/slot1`), SoundTrigger HAL not found. None of these is unique to the crash instant; they are not claimed as root causes.
- No Java `FATAL EXCEPTION` is present before the crash wave; the failure is native.

## 5. Kernel log (`/proc/last_kmsg`) and automatic reboot to recovery

**File:** `01_evidence/last_kmsg_diag29.txt` — 15,909 bytes, 119 lines. Ends at kernel 34.467625 s.

| Check | Result |
|---|---|
| `Kernel panic` | 0 |
| `Attempted to kill init` | 0 |
| `InitFatalReboot` | **present** — `InitFatalReboot: signal 11` at 33.673702 s |
| `exited 4 times before boot completed` | 0 |
| `Restarting system with command 'recovery'` | present at 34.460029 s |
| `sec_reboot` | `sec_reboot (104, recovery)` |
| Footer | `No errors detected` |
| Last reset | `Last reset was reset (RST_STAT=0x800)` |

Excerpt of the decisive tail:

```
[   33.673702]  [B3:            init:     1] init: InitFatalReboot: signal 11
[   33.746327]  [B3:            init:     1] init:   #00 pc 000a730f  /system/bin/init (android::init::InitFatalReboot(int)+158)
[   33.762254]  [B3:            init:     1] init:   #01 pc 000a76c5  /system/bin/init (android::init::InstallRebootSignalHandlers()::$_0::__invoke(int)+20)
[   33.778901]  [B3:            init:     1] init:   #02 pc 00073300  /system/lib/bootstrap/libc.so (__restore)
[   33.795649]  [B3:            init:     1] init:   #03 pc 000438f8  /system/bin/init (android::init::Action::CheckEvent(...) const+128)
[   34.460029]  [B0:            init:     1] init: Restarting system with command 'recovery'.
[   34.466587]  [B0:            init:     1] init: sec_reboot (104, recovery)
```

Interpretation supported by the log: `init` received SIGSEGV while in its action/event checking path, its fatal-signal handler printed the backtrace, and the system was restarted into recovery. This explains the automatic transition from the boot logo/Android boot to TWRP. The kernel log does not state what corrupted or diverted init's execution; that remains unproven.

## 6. Tombstones and dropbox after the diagnostic boot

**Location:** `01_evidence/tombstones/`, `01_evidence/dropbox/`, summary in `01_evidence/tombstones_state.txt`.

- `tombstone_00` and `tombstone_01` (with `.pb` files) are byte-identical to the previous 2026-12-29 test: both are from the earlier 2026-12-29 10:42:40 UTC crashes (composer null PC and health-service non-exec PC). They were **not** overwritten by the diagnostic boot.
- `tombstone_02`, `tombstone_02.pb`, `tombstone_03`, `tombstone_03.pb` are zero-byte slots created during the diagnostic boot. The system rebooted into recovery while crashes were still being dumped, so no complete new tombstone was saved in `/data/tombstones`.
- Dropbox contains the same four old `storage_trim` entries, plus:
  - `SYSTEM_TOMBSTONE@1798543100005.txt` and `@1798543100148.txt` (and matching `.dat`) — these contain the **10:42:40 UTC** old composer/health tombstones, copied on boot, not new crashes.
  - `SYSTEM_TOMBSTONE@1798543104826.txt` and `SYSTEM_TOMBSTONE_PROTO_WITH_HEADERS@1798543104365.dat` — zero bytes.
- Therefore the new crashes are documented primarily by the logcat `F DEBUG` blocks and the kernel `InitFatalReboot` record.

## 7. Comparison with earlier tests

| Aspect | 2026-12-27 12:03 UTC | 2026-12-28 01:01 UTC | 2026-12-28 20:45 UTC, first 29 test | 2026-12-28 20:45 UTC, diagnostic 29 test |
|---|---|---|---|---|
| Build type | `eng`, debuggable | `user` | display `userdebug`, active `user` | same, active `user` |
| Userspace logcat | Captured after ADB | none | none (ADB never appeared) | **captured from ~12 s after boot start** |
| Codec2 raw decoder | `c2.android.raw.decoder` ×2, then `failed config`/ION ioctl | not captured | not captured | **`c2.android.raw.decoder` ×2 immediately before system_server SIGSEGV** |
| Crash pattern | composer/system_server/systemui SIGSEGV after Codec2 | init 4× repeat loop across 14 services | freeze; 2 tombstones (composer null PC, health-service non-exec PC); NDK MediaCodec breakpoint exceptions in kernel log | crash wave at 11:18:23.864–24.011; init SIGSEGV triggers reboot to recovery |
| Kernel log | no panic | 1,731 lines to 589.96 s, no panic | 179 lines to 69.58 s, manual reset RST_STAT=0x100 | 119 lines to 34.47 s; `InitFatalReboot: signal 11`, reboot to recovery, RST_STAT=0x800 |

What this adds: the 2026-12-27 Codec2/raw-decoder trigger is now confirmed to occur in `system_server` on the 2026-12-28 20:45 UTC rebuild as well, immediately before the first fatal signal in the crash wave. The late freeze seen in the first 29 test and the earlier breakpoint exceptions in `NDK MediaCodec_` threads are consistent with the same failure domain, but the earlier test had no userspace log to prove the sequence.

## 8. Proven observations vs hypotheses

### Proven

1. Diagnostic `system/build.prop` was installed in TWRP and verified by read-only re-pull (SHA-256 `aa2f7eac…c899`).
2. Active props remained `ro.build.type=user`, `ro.debuggable=0`, `ro.secure=1`, `ro.adb.secure=1`; init logcat records overrides from `userdebug`→`user` and `0`→`1`. `persist.sys.usb.config=adb` was active.
3. ADB connected at 11:18:01 UTC; a 14,508-line logcat was captured until 11:18:24.851 UTC.
4. Two `system_server` threads (3934/3935, `NDK MediaCodec_`) allocated `c2.android.raw.decoder` at 11:18:23.759/23.766; thread 3934 created a block pool with allocatorID 16 at 23.860/23.865 and died with SIGSEGV at 23.874.
5. Fatal signals hit composer, bootanimation, `system_server`, power HAL, sensors HAL, and systemui between 11:18:23.864 and 11:18:24.011.
6. `/proc/last_kmsg` records `InitFatalReboot: signal 11` at 33.673702 s and `Restarting system with command 'recovery'` at 34.460029 s; no kernel panic.
7. `system/build.prop` was restored and verified byte-identical to the original (SHA-256 `ce0324f6…ac8e`).
8. Tombstones 00/01 are unchanged from the previous test; tombstone slots 02/03 are zero-byte because the reboot interrupted crash dumping.

### Hypotheses / not proven

- **Causal link between the two simultaneous `c2.android.raw.decoder` sessions and the crash wave:** the timing is tight and matches the 27 build pattern, but logcat does not show an explicit codec error or ION ioctl failure before the SIGSEGV in this run. The logcat does show `Failed to query component interface for required system resources: 6` and an SELinux ioctl denial in the crashing thread, but their causal role is unknown.
- **Whether the SELinux denial `ioctlcmd=4902` on `/system/framework/telephony-common.jar` is relevant:** unusual path/command; could be an artifact of the crashing thread, not necessarily the initiator. No claim is made.
- **Whether init's SIGSEGV is a consequence of the same memory corruption:** temporal coincidence and the crash wave make it likely, but init's faulting memory/stack is not captured.
- **Why two raw decoder allocations occur at boot:** not established. Both are in `system_server` threads; the caller inside system_server is not identified in the logcat excerpt.
- **Relationship to the 2026-12-28 01:01 build's stack-canary/Scudo crash loop:** same general class of native memory corruption, but no direct binary-level comparison is made here.

## 9. Suggested next steps for the ROM developer

1. **Use the new capture as the primary Codec2 failure trace.** Focus on why two `c2.android.raw.decoder` instances are allocated simultaneously in `system_server` during boot and why the crash occurs right after output block-pool creation with allocatorID 16. Compare with the 2026-12-27 sequence (`c2.android.raw.decoder` ×2 → `failed config` → ION ioctl → SIGSEGV).
2. **Audit the Codec2 software raw decoder and buffer allocator path on this 32-bit Exynos kernel** (`media.swcodec`, `C2Store : Using ION`, `CCodecBufferChannel`, allocatorID 16), including the `Failed to query component interface for required system resources: 6` message and the `ioctlcmd=4902` SELinux denial.
3. **Keep the early-ADB capture method for the next build:** set/enable `persist.sys.usb.config=adb` and preload `/data/misc/adb/adb_keys` (or build an `eng`/`userdebug` image whose active props match), because the build's active props are `user` and `ro.adb.secure=1` despite the `userdebug` display id. No ro.* edits are needed for logcat if ADB is enabled and authorized.
4. **Ensure the next build's failure data survives:** if init reboots to recovery, complete tombstones are not written. A pstore/ramoops or persistent logger would preserve more, but logcat up to the crash is already sufficient to correlate the final Codec2 messages.
5. **Investigate the init SIGSEGV separately** if the Codec2 path is fixed and init still faults; currently it is likely part of the same crash wave but its own fault address/backtrace are not available.

## 10. Artifact index

All paths are relative to the bundle root (`crdroid_dev_bundle_2026-12-29_diag/`):

- `REPORT_2026-12-29_diag.md` — this report.
- `README.md` — short bundle overview.
- `01_evidence/build_verification.txt` — build/ZIP identity and prop hashes.
- `01_evidence/prop_override_evidence.txt` — active props, product/system_ext prop lines, init override lines.
- `01_evidence/props/system_build.prop.original` — original `system/build.prop`.
- `01_evidence/props/system_build.prop.diagnostic_modified` — temporary diagnostic copy.
- `01_evidence/props/product_build.prop`, `system_ext_build.prop` — files that overrode `ro.build.type` and `ro.adb.secure`.
- `01_evidence/logcat_stream_1_20261229_141801.txt` — full early logcat stream (14,508 lines, 1,866,198 bytes).
- `01_evidence/logcat_dump_1_20261229_141801.txt` — `logcat -d` snapshot (4,264 lines, 550,872 bytes).
- `01_evidence/crash_sequence_excerpt.txt` — curated verbatim crash/Codec2/init excerpts.
- `01_evidence/last_kmsg_diag29.txt` — `/proc/last_kmsg` after the diagnostic boot (15,909 bytes, 119 lines).
- `01_evidence/last_kmsg_key_excerpt.txt` — init fatal reboot and tail excerpt.
- `01_evidence/tombstones/` — current tombstone files (00/01 old, 02/03 zero-byte).
- `01_evidence/tombstones_state.txt` — sizes/hashes and comparison with previous test.
- `01_evidence/dropbox/` — dropbox files pulled from `/data/system/dropbox`.
- `01_evidence/snapshots/getprop_uptime14s.txt`, `ps_uptime14s.txt`, `date.txt`, `uptime.txt` — early-boot device snapshots.
- `01_evidence/boot_attempt/watch.log`, `status.log`, `watch_newbuild.ps1` — host monitor outputs/script.
- `01_evidence/device_state_after.txt` — TWRP battery/charger state after the test.
- `MANIFEST.txt`, `SHA256SUMS.txt` — bundle file listing and checksums.
