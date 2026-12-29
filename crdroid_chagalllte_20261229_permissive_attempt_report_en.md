# crDroid 13.2 (Android 17) SM-T805 `chagalllte` — SELinux-permissive attempt, ADB/logcat capture, and two post-patch boot tests

**Report date:** 2026-12-29 (tests at ~11:29–11:37 UTC and ~11:40–11:45 UTC)  
**Device:** Samsung Galaxy Tab S 10.5 SM-T805 (`chagalllte`), Exynos 5420, 32-bit ARM  
**Tested build:** `crDroidAndroid-17.0-20261228-chagalllte-v13.2 (1).zip` — same 2026-12-28 20:45:23 UTC rebuild as earlier reports  
**ZIP SHA-256:** `5b36f839f0c2ae0ca8933f5bddb8513424f0236011b29b608c9912c9edfe816d` (954,281,369 bytes)  
**Kernel:** `3.4.113-revived-g6b48d0ff-dirty`  
**Active build props:** `ro.build.type=user`, `ro.secure=1`, `ro.debuggable=0`, `ro.adb.secure=1`  
**Temporary changes for this attempt:** BOOT partition cmdline patched to add `androidboot.selinux=permissive`; `system/build.prop` temporarily got one appended line, `persist.sys.usb.config=adb`. **Both were restored and verified.**  
**Follow-up status:** this is a **new standalone report**. Earlier 27/28/29 and diagnostic-29 reports and bundles are unchanged.

## 1. Executive summary

1. **The SELinux-permissive attempt did not work, and could not work on this build.** The BOOT image header cmdline was patched and verified, but during the logged boot the device still reported `ro.boot.selinux=enforcing`, and **all 199 `avc: denied` records in logcat end in `permissive=0`** (last one at 11:41:19.856 UTC). AOSP `init` is compiled with `-DALLOW_PERMISSIVE_SELINUX=0` unless the product is `debuggable` (`Android.bp`); this ROM's active props are `user`/`ro.debuggable=0` because `/system/product/etc/build.prop` overrides `ro.build.type` to `user`. The cmdline token is therefore ignored. Real permissive mode requires a genuinely debuggable build (or a patched `init`/policy, not just cmdline).
2. **The ADB key and early logcat capture work on this `user` build.** With the host key already in `/data/misc/adb/adb_keys`, the single temporary line `persist.sys.usb.config=adb` in `system/build.prop` brought Android ADB up at **11:40:58 UTC**, about 19–20 s after the reboot command. A **13,802-line / 1,800,383-byte** early logcat stream was captured until **11:41:21.266 UTC**, when the ADB session died.
3. **The same Codec2 / `c2.android.raw.decoder` / ION failure sequence precedes the crash again.** In Boot B logcat, two `system_server` threads allocated `c2.android.raw.decoder` 4 ms apart (11:41:20.948/20.952), both created input/output block pools with allocatorID 16 (pool IDs 17–20), `media.swcodec` logged `We have a failed config` twice (11:41:21.264/265), and `system_server` logged `ion: ioctl c0044901 failed with code -1: Invalid argument` (11:41:21.266). Immediately afterward the multi-process crash wave began.
4. **In Boot A the `system_server` crash was captured directly in a tombstone.** At **11:29:44.448 UTC**, `system_server` pid 3621, thread `NDK MediaCodec_` (tid 3890), died with `SIGSEGV / SEGV_ACCERR` — *trying to execute non-executable memory* — with `pc = 0xae67a000` in `/system/lib/libcodec2_vndk.so` (mapping offset `0x84000`), `lr = 0xae676035`, and `r6 = 0xc0084902` (the `ION_IOC_MAP` request code; register contents only, not proof of the syscall at that instant).
5. **After the patched boot, the device no longer auto-rebooted to TWRP in these two runs; instead `init` stayed up and services crash-looped until manual reset.** Boot A ran 525.8 s (266 `exited 4 times before boot completed` lines), Boot B ran 262.6 s (426 such lines). Neither kernel log contains `InitFatalReboot` or `Kernel panic`; both end with manual reset `RST_STAT=0x100`. This differs from the 11:18 UTC boot in the previous diagnostic report, where `init` itself died with signal 11 at 33.67 s and rebooted to recovery. The difference is **not** permissive mode (Boot B was proven enforcing); it is likely a different downstream outcome of the same crash wave.
6. **Boot B crash wave:** `adbd` crashed at 11:41:21.428 with a null-pointer SIGSEGV (killing the logcat session), `com.android.phone` crashed at 11:41:21.669 executing non-executable memory (`SEGV_ACCERR`, fault `0xb0d11000`), and `media.extractor` died with `SIGILL` at 11:41:22.955. No system_server tombstone was saved from Boot B; its death at ~11:41:21.3 is strongly indicated by the identical precursor and the crash wave, but is not directly proven by a Boot B tombstone.
7. **Everything was restored:** original 8 MB BOOT backup written back and readback-verified (SHA-256 `187b8617…700c9`), original `system/build.prop` restored and readback-verified (SHA-256 `ce0324f6…ac8e`). `/data/misc/adb/adb_keys` was intentionally kept for future early-ADB tests. Device is in TWRP, battery 45%, charger `Charging` at 1000 mA.

## 2. Temporary changes and why permissive failed

### 2.1 BOOT cmdline patch

| Item | Value |
|---|---|
| Pre-test BOOT backup (8,388,608 bytes) | `diag29_boot_current_backup.img`, SHA-256 `187b86174eec3a0151d8e30ad9900c49c673f008aebf77eae5f00eb1002700c9` |
| Prefix check | first 6,266,896 bytes equal `boot.img` in ZIP, SHA-256 `87a2875d5cd8e60388df0820ed5608fd0608e5dec09711264ff6f20cc519992f`; tail after that is non-zero and was preserved |
| Patched image (test only) | SHA-256 `930ccb4867de19deef127e1a9030fbb9522c9b0bc1f70c779c8127210714cad9` |
| Difference | exactly 30 bytes changed at file offsets 64–93 (Android boot header v0 cmdline field): `androidboot.selinux=permissive` |
| Header check | `ANDROID!`, kernel_size 4,953,008, ramdisk_size 1,309,952, page_size 2048, header_version 0, extra_cmdline empty |
| Write verification | dd write to `/dev/block/bootdevice/by-name/BOOT`, sync, dd readback → SHA-256 matched patched image |
| Restore verification | original backup written back, readback SHA-256 `187b86174eec3a0151d8e30ad9900c49c673f008aebf77eae5f00eb1002700c9` |

Note: `/proc/cmdline` on this Samsung device already contains multiple `androidboot.*` tokens from the bootloader; the patch added the permissive token in the image header but did not change the final SELinux state (see below).

### 2.2 Proof that SELinux remained enforcing in Boot B

`getprop` snapshot at 2026-12-29 11:41:01 UTC (uptime 14.42 s):

```
[persist.sys.usb.config]: [adb]
[ro.adb.secure]: [1]
[ro.boot.selinux]: [enforcing]
[ro.build.selinux]: [1]
[ro.build.selinux.enforce]: [1]
[ro.build.type]: [user]
[ro.debuggable]: [0]
[ro.secure]: [1]
```

Audit evidence in the 13,802-line logcat stream:

- `avc:  denied` lines: **199**
- those with `permissive=0`: **199**; with `permissive=1`: **0**
- last `permissive=0` record: **11:41:19.856 UTC**, 1.4 s before `system_server`'s last log line.

Reason (AOSP `system/core/init/Android.bp`, present in the source snapshot used for this analysis):

- default `libinit_cc_defaults`: `-DALLOW_PERMISSIVE_SELINUX=0`
- `product_variables.debuggable.cppflags`: `-UALLOW_PERMISSIVE_SELINUX -DALLOW_PERMISSIVE_SELINUX=1`

The active ROM is `user` (`ro.debuggable=0`), so the prebuilt `init` was compiled with permissive SELinux disallowed and `IsEnforcing()` returns true regardless of `androidboot.selinux=permissive`. The earlier diagnostic report already established that the ROM's own `product/etc/build.prop` overrides `ro.build.type=user`.

**Implication:** do not spend further boot tests on cmdline-based permissive on this exact build. It would need a real `userdebug`/`eng` build (with the product/system_ext prop overrides corrected) or a deliberately modified `init`/policy image.

### 2.3 Temporary ADB enablement and restore

- Original `system/build.prop` SHA-256: `ce0324f66be2bec500f112f4ce5817fe391b24bcf9db439099e411a57856ac8e`
- Boot-test copy (only one line appended): `persist.sys.usb.config=adb`; SHA-256 `63ade46a6654263dfafa6454904b8a29da24ce532eeb35d0e5a8fcf9f8939a89`
- After Boot B, `system/build.prop` restored to the original and verified from a read-only SYSTEM mount: SHA-256 `ce0324f66be2bec500f112f4ce5817fe391b24bcf9db439099e411a57856ac8e`, `grep -c persist.sys.usb.config` = 0.
- `persist.sys.usb.config` is not stored in `/data/property/persistent_properties` after restore (verified: binary does not contain `persist.sys.usb.config`; it still contains `persist.adb.nonblocking_ffs`). This is why Android ADB did not appear in Boot A (which ran with the restored original build.prop and no USB-config line) and why adding the line was required for Boot B.
- `/data/misc/adb/adb_keys` (714 bytes, host key) is kept in `/data` for future early-ADB captures.
- No `/data` format was performed.

## 3. Test timeline (UTC)

| Time (UTC) | Event |
|---|---|
| 11:27 | BOOT partition backed up (8 MB); patched image built and written in TWRP; readback verified. |
| 11:29:01 | Host monitor started; `adb reboot` issued at 11:29:03. |
| 11:29–11:37 | **Boot A** (patched BOOT, original build.prop, no ADB since `persist.sys.usb.config=adb` absent). |
| 11:29:39.677 / .811 | Two zero-byte `SYSTEM_TOMBSTONE_PROTO_WITH_HEADERS` dropbox entries. |
| 11:29:42.730 | Zygote forked child `com.android.se` crashes in linker `__dl_soinfo::get_soname()` (fault `0xab`). |
| 11:29:43.782 | Zygote forked child `m.android.phone` crashes identically. |
| 11:29:44.448 | `system_server` / `NDK MediaCodec_` crashes with `SEGV_ACCERR` executing non-executable memory at `libcodec2_vndk.so` offset `0x84000`. |
| 11:33:45.123–11:37:21.310 | 44 `audioserver` tombstones, one every ~5.0 s, all in `AudioFlinger::onFirstRef()+560` (null deref). |
| ~11:37:56 | Boot A ends with manual reset to TWRP after 525.78 s kernel uptime (no panic, no init fatal reboot, `RST_STAT=0x100`). |
| 11:38:26 | TWRP observed; Boot A `last_kmsg`, tombstones, dropbox pulled. |
| 11:40:29 | TWRP: append `persist.sys.usb.config=adb` to `system/build.prop`; verify hash `63ade46a…9a89`. |
| 11:40:37 | Host monitor started; `adb reboot` issued at 11:40:39. |
| 11:40:46.6 | Kernel boot inferred from snapshot (`uptime 14.42 s` at 11:41:01). |
| 11:40:58 | Android ADB connected (`FIRST_ANDROID_ADB at elapsed=20`). |
| 11:40:58–11:41:21.266 | **Boot B** logcat stream captured: 13,802 lines, 1,800,383 bytes. |
| 11:41:20.948–21.266 | Codec2 double allocation / failed config / ION ioctl failure sequence (see §5). |
| 11:41:21.428 | `adbd` SIGSEGV (null deref) — logcat stream ended and ADB disappeared. |
| 11:41:21.669 | `com.android.phone` SIGSEGV `SEGV_ACCERR` executing non-executable memory. |
| 11:41:22.955 | `media.extractor` SIGILL. |
| ~11:45:09 | Manual reset to TWRP; Boot B `last_kmsg` ends at 262.62 s; no kernel panic / no init fatal reboot; `RST_STAT=0x100`. |
| 11:45:44 | TWRP observed (uptime 27.66 s), evidence pulled. |
| ~11:46–11:47 | BOOT restored from 8 MB backup + readback verified; `system/build.prop` restored + verified. Battery 45%, charger `Charging` 1000 mA. |

## 4. Boot A evidence (patched BOOT, no ADB, 11:29–11:37 UTC)

### 4.1 Kernel log (`01_evidence/boot_a/last_kmsg_boot_a.txt`)

- 1,279 lines, 216,672 bytes, ends at kernel uptime **525.782893 s**.
- `InitFatalReboot`: **0**; `Restarting system`: **0**; `Kernel panic`: **0**; `exited 4 times before boot completed`: **266**.
- Counts by service: `vendor.gnss_service` 95, `zygote` 95, `audioserver` 52, `media` 19, `cameraserver` 5.
- Footer: `No errors detected`; `Last reset was reset (RST_STAT=0x100)` (manual reset).

### 4.2 `system_server` tombstone (the key direct capture)

Recovered as a partial/temporary dump in `/data/tombstones`:
`tombstone_06.pb1153125479721618858.pb.tmp` (protobuf, 27,292 bytes) and
`tombstone_06.pb1153125479721618858.pb.tmp4903048511650062492.pb.txt.tmp` (text, 43,413 bytes).

```
Timestamp: 2026-12-29 11:29:44.448536884+0000
Process uptime: 17s
Executable: /system/bin/app_process32
Cmdline: system_server
pid: 3621, ppid: 3374, tid: 3890, name: NDK MediaCodec_  >>> system_server <<<
uid: 1000
signal 11 (SIGSEGV), code 2 (SEGV_ACCERR), fault addr 0xae67a000 (read)
Cause: trying to execute non-executable memory.
    r4  00000000  r5  ae67e348  r6  c0084902  r7  5b07d418
    ip  5b07d3a0  sp  5b07d3a0  lr  ae676035  pc  ae67a000
    error_code 8000000f
1 total frames
backtrace:
      #00 pc 00000000  /system/lib/libcodec2_vndk.so (offset 0x84000)
```

Observations:

- The fault is an instruction fetch at `0xae67a000` inside the `libcodec2_vndk.so` mapping; register `lr = 0xae676035` is also in that mapping; tombstone memory at `pc` contains readable ARM code bytes (`e28fc600 e28cca03 e5bcfa60 d4d4d4d4`), yet the mapping was not executable (`SEGV_ACCERR`).
- `r6 = 0xc0084902` equals `_IOWR('I', 2, ion_fd_data)` = `ION_IOC_MAP` on this kernel's ION header encoding. This is a register value at crash time, not proof that an ioctl was executing at that instruction; however it matches the earlier diagnostic logcat's `ioctlcmd=4902` SELinux denial in the same `NDK MediaCodec_` thread immediately before the crash.
- The process is `system_server`, thread name `NDK MediaCodec_`, which matches the two threads that allocate `c2.android.raw.decoder` in the earlier diagnostic boot.

### 4.3 Other Boot A crashes

- **Zygote forked children** (`01_evidence/boot_a/dropbox/SYSTEM_TOMBSTONE@1798543783861.txt.gz`, `@1798543784501.txt.gz`):
  - 11:29:42.730, `com.android.se` (pid 4023, uid 1068, process uptime 2 s): `signal 11 (SIGSEGV), code 1 (SEGV_MAPERR), fault addr 0x000000ab (read)`, 37 frames, top frame `#00 pc 0003ac04 /apex/com.android.runtime/bin/linker (__dl_soinfo::get_soname() const+0)`, called via `__dl_find_libraries` / `__dl_do_dlopen` / `dlopen` / `art::Plugin::Load` / `art::Runtime::EnsurePluginLoaded` / `art::Runtime::InitNonZygoteOrPostFork`.
  - 11:29:43.782, `m.android.phone` (pid 4026, uid 1001, process uptime 3 s): same fault (`0xab`) and same top stack.
  - Matching protobuf dropbox entries: `SYSTEM_TOMBSTONE_PROTO_WITH_HEADERS@1798543783745.dat`, `@1798543784386.dat`; zero-byte entries `@1798543779677.dat`, `@1798543779811.dat` at 11:29:39.
- **`audioserver` loop** (`01_evidence/boot_a/tombstones/`): 44 plain tombstones from 11:33:45.123 to 11:37:21.310, interval ~5.0 s, each `signal 11 (SIGSEGV), code 1 (SEGV_MAPERR), fault addr 0x00000000 (read)`, `Cause: null pointer dereference`, uid 1041, 3 frames:
  - `#00 pc 00081e04 /system/bin/audioserver (android::AudioFlinger::onFirstRef()+560)`
  - `#01 pc 0003c347 /system/bin/audioserver (main.cfi+286)`
  - `#02 pc 0004a049 /apex/com.android.runtime/lib/bionic/libc.so (__libc_init+72)`
- The other 6 of the 50 tombstone slots (`tombstone_09`..`tombstone_14`) are zero-byte. Full contents are in `01_evidence/boot_a/tombstones/` (102 files) and `01_evidence/boot_a/dropbox/` (17 files).

## 5. Boot B evidence (patched BOOT + `persist.sys.usb.config=adb`, 11:40–11:45 UTC)

### 5.1 Early logcat capture

- Artifact: `01_evidence/boot_b/logcat_stream_1_20261229_144058.txt` — 13,802 lines, 1,800,383 bytes; first buffered line 11:40:54.286, last line **11:41:21.266**.
- Snapshot: `getprop`, `ps -A`, `date` (`Tue Dec 29 11:41:01 GMT 2026`), `uptime` (`14.42 26.30`); all in `01_evidence/boot_b/snapshots/`.
- Active props remained `user` (`ro.build.type=user`, `ro.debuggable=0`, `ro.secure=1`, `ro.adb.secure=1`) with `persist.sys.usb.config=adb`; ADB connected at 11:40:58 UTC.
- `ro.boot.selinux=enforcing`; all 199 `avc: denied` lines have `permissive=0` (see §2.2).

### 5.2 Codec2 / `c2.android.raw.decoder` / ION sequence

Verbatim excerpt (`01_evidence/boot_b/codec_sequence_excerpt.txt`):

| Time (UTC) | PID/TID | Tag / process | Message |
|---|---|---|---|
| 11:41:20.948 | 3653/3948 | system_server `CCodec` | `allocate(c2.android.raw.decoder)` |
| 11:41:20.952 | 3653/3947 | system_server `CCodec` | `allocate(c2.android.raw.decoder)` |
| 11:41:20.964 | 3495/4047 | media.swcodec `C2Store` | `Using ION` |
| 11:41:20.971 / .973 | 3653/3947, 3948 | system_server `CCodec` | `Created component [c2.android.raw.decoder]` ×2 |
| 11:41:21.187 / .188 | 3653/3948, 3947 | system_server `CCodec` | `[c2.android.raw.decoder] buffers are bound to CCodec for this session` ×2 |
| 11:41:21.196 / .208 | 3653/3948, 3947 | system_server | `Failed to query component interface for required system resources: 6` ×2 |
| 11:41:21.213 | 3653/3948 | system_server `C2Store` | `Using ION` |
| 11:41:21.244 | 3653/3948 | `CCodecBufferChannel` | `[c2.android.raw.decoder#927] Created input block pool with allocatorID 16 => poolID 17 - OK (0)` |
| 11:41:21.254 | 3653/3947 | `CCodecBufferChannel` | `[c2.android.raw.decoder#255] Created input block pool with allocatorID 16 => poolID 18 - OK (0)` |
| 11:41:21.256–.257 | 3653/3948 | `CCodecBufferChannel` | `#927` output block pool allocatorID 16 => poolID 19; configured |
| 11:41:21.260–.261 | 3653/3947 | `CCodecBufferChannel` | `#255` output block pool allocatorID 16 => poolID 20; configured |
| 11:41:21.264 / .265 | 3495/4026, 4047 | media.swcodec `Codec2-ComponentInterface` | `We have a failed config` ×2 |
| 11:41:21.266 | 3653/3947 | system_server `ion` | `ioctl c0044901 failed with code -1: Invalid argument` |

Notes:

- `c0044901` = `_IOWR('I', 1, ion_handle_data)` = `ION_IOC_FREE` on this kernel's ION encoding. The same message also appears earlier in Boot B from other processes (11:40:59.405 pid 3396 graphics allocator, 11:40:59.422 pid 3430 surfaceflinger, 11:41:00.510 pid 3573 bootanimation, 11:41:00.676 pid 3397 composer), so `ION_IOC_FREE` returning `EINVAL` is not by itself unique to the crash. The last occurrence is from the same `system_server` thread (tid 3947) that owned `c2.android.raw.decoder#255`, 2 ms after the two `failed config` messages and immediately before the stream ends.
- The logcat stream contains **zero** `Fatal signal` lines before it ends; the stream is cut off because `adbd` crashed at 11:41:21.428 (see below), so the crash-wave fatal-signal lines that `libc` would have printed to logcat never reached the host.

### 5.3 Crash wave after the Codec2 sequence

| Time (UTC) | Process / tombstone | Signal / fault | Top frame |
|---|---|---|---|
| 11:41:21.428 | `adbd` pid 3441, tid 3597 (`shell svc 3595`), uptime 25 s — `tombstone_15` | SIGSEGV code 1 `SEGV_MAPERR`, fault `0x0`, null pointer dereference | `#00 pc 0001d766 /apex/com.android.adbd/bin/adbd (offset 0x8f000)`; 1 frame |
| 11:41:21.669 | `com.android.phone` pid 4085, tid 4085, uid 1001 — `tombstone_16` | SIGSEGV code 2 `SEGV_ACCERR`, fault `0xb0d11000 (read)`, `error_code 8000000f` | `#00 pc b0d11000 <unknown>`, `#01 pc b0d0e309 <unknown>` (executing non-executable memory; `pc=b0d11000`, `lr=b0d0e309`) |
| 11:41:22.955 | `media.extractor aextractor` pid 3474, tid 3547 (`binder:3474_1`), uid 1040, uptime 26 s — `tombstone_17` | SIGILL code 1 `ILL_ILLOPC` | `#00 pc 00000052 /system/lib/mediametricsservice-aidl-V1-cpp.so (offset 0x4000)`; 1 frame |

`adbd`'s crash is the direct explanation for ADB/logcat disappearing at that moment. The device did not reboot: its kernel log continues to 262.6 s and ends with a manual-reset footer.

### 5.4 What happened to `system_server` in Boot B

- Its last log lines are the Codec2/ION sequence ending at **11:41:21.266**.
- **No system_server tombstone exists in `/data/tombstones` for Boot B**, and the crash-dump dropbox entries created during this window (`SYSTEM_TOMBSTONE_PROTO_WITH_HEADERS@1798544480100.dat`, `@…480465.dat`, `@…481202.dat`) are all zero bytes. BootReceiver did, at 11:41:17–19, copy six old Boot A `audioserver` tombstones into dropbox; those are unrelated to Boot B's crash wave.
- Boot B's dropbox therefore contains no direct system_server crash record. The inference that `system_server` died at ~11:41:21.2–21.4 rests on the identical repeating precursor (two raw decoders → failed config → ION ioctl failure) and the immediate multi-process crash wave, but it is **not directly proven** for Boot B; only Boot A has the system_server tombstone showing `NDK MediaCodec_` executing at the `libcodec2_vndk.so` address.

### 5.5 Boot B kernel log (`01_evidence/boot_b/last_kmsg_boot_b.txt`)

- 1,170 lines, 181,370 bytes, ends at **262.620131 s**.
- `InitFatalReboot`: **0**; `Restarting system`: **0**; `Kernel panic`: **0**; `exited 4 times before boot completed`: **426**.
- Counts by service: `vendor.health-default` 43, `vendor.wifi_hal_legacy` 43, `vendor.gnss_service` 43, `mediaextractor` 43, `vendor.hwcomposer-2-1` 43, `adbd` 43, `gpsd` 43, `zygote` 42, `gpu` 42, `audioserver` 28, `surfaceflinger` 13.
- Footer: `No errors detected`; `Last reset was reset (RST_STAT=0x100)` (manual reset to TWRP; not an `init` fatal reboot and not a kernel panic).

## 6. Tombstone and dropbox state after Boot B

- `/data/tombstones` (`01_evidence/boot_b/tombstones/`, 102 files): 50 plain slots = 41 remaining Boot A `audioserver` tombstones + 6 zero-byte slots + 3 new Boot B tombstones (`tombstone_15` adbd, `tombstone_16` com.android.phone, `tombstone_17` media.extractor). Also two zero-byte `tombstone_11.pb…tmp` files from BootReceiver processing. Slots are overwritten in place, so earlier Boot A entries are gradually replaced.
- `/data/system/dropbox` (`01_evidence/boot_b/dropbox/`, 32 files): 17 files existing before Boot B + 15 new files. The 15 new files are six `SYSTEM_TOMBSTONE@…` text gz + six matching proto files (copies of Boot A audioserver tombstones made by BootReceiver at 11:41:17–19) plus three zero-byte `SYSTEM_TOMBSTONE_PROTO_WITH_HEADERS@…` files at 11:41:20–21.
- No complete Boot B system_server tombstone exists; see §5.4.

## 7. Proven observations vs hypotheses

### Proven

1. The BOOT cmdline patch changed only 30 bytes and was verified on write and readback; the original 8 MB backup restored byte-identically (`187b8617…700c9`).
2. During Boot B the active SELinux state was enforcing: `ro.boot.selinux=enforcing` and 199/199 `avc: denied` records with `permissive=0`; the build remained `ro.build.type=user`, `ro.debuggable=0`.
3. `persist.sys.usb.config=adb` + preloaded `/data/misc/adb/adb_keys` enabled ADB at 11:40:58 UTC and allowed a 13,802-line early logcat capture on this user build.
4. Boot A: `system_server` thread `NDK MediaCodec_` died at 11:29:44.448 with `SIGSEGV/SEGV_ACCERR` (execute non-executable memory) at `libcodec2_vndk.so` offset `0x84000`; zygote children crashed in linker `get_soname`; `audioserver` crashed 44 times in `AudioFlinger::onFirstRef()+560`; init/service loops continued for 525.8 s until manual reset.
5. Boot B: two `system_server` threads allocated `c2.android.raw.decoder` 4 ms apart; both created allocatorID 16 pools; `media.swcodec` logged two `We have a failed config`; `system_server` tid 3947 logged `ION_IOC_FREE` (`c0044901`) `EINVAL`; then adbd, com.android.phone, and media.extractor crashed within 1.7 s; kernel/service loops continued to 262.6 s until manual reset.
6. Neither post-patch boot produced `InitFatalReboot`, a kernel panic, or an automatic reboot to recovery.
7. Both temporary changes were fully restored and verified; `/data/misc/adb/adb_keys` and `/data` contents otherwise preserved.

### Hypotheses / not proven

- **Causal role of the double `c2.android.raw.decoder` allocation / ION path.** The timing is repeatable across the 12-27 `eng` build, the 12-28 enforcing diagnostic boot, Boot A, and Boot B, but neither logcat provides an explicit "codec caused the segfault" message, and `ION_IOC_FREE EINVAL` also occurs in unrelated processes. The caller inside `system_server` that opens two raw decoders simultaneously at boot is not identified in these logs.
- **Why permissive cmdline was ignored:** source analysis points to `ALLOW_PERMISSIVE_SELINUX=0` on non-debuggable builds; the device evidence (`ro.boot.selinux=enforcing`, `permissive=0`) is consistent with that. The binary-level build config of the exact ROM `init` was not disassembled here.
- **Whether SELinux denials contribute to any crash.** Enforcing boots and the 12-27 `eng` boot (different crash signature `failed config`/ION) both failed; no permissive data exists to test the counterfactual.
- **Boot B system_server death** is inferred, not directly tombstoned; only Boot A directly records the `NDK MediaCodec_` crash.
- **adbd, com.android.phone, and media.extractor crashes** are temporally part of the same crash wave but their fault mechanisms (null deref in adbd, execute fault in phone, SIGILL in media.extractor) are not explained by the Codec2 evidence alone; they could be consequences of shared corruption or separate effects.
- **Why `init` survived in Boot A/B but fatal-rebooted in the earlier 11:18 diagnostic boot.** Likely nondeterministic extent of the crash wave; not explained.
- **`audioserver` `AudioFlinger::onFirstRef` null deref and zygote-child linker `get_soname` null deref** are new reproducible crash signatures from the post-patch boots; their relationship to Codec2 or to a common memory/allocator fault is unknown.

## 8. Recommendations for the ROM developer

1. **Focus on the repeatable Codec2 raw-decoder/ION sequence.** In `system_server`, two threads (`NDK MediaCodec_`) allocate `c2.android.raw.decoder` almost simultaneously at boot; both get `allocatorID 16` block pools; `media.swcodec` then reports `We have a failed config`; immediately after, `system_server` dies executing non-executable memory inside `libcodec2_vndk.so` (Boot A) and `adbd`/`com.android.phone`/`media.extractor` crash (Boot B). Suggested audit points: the in-process `MediaCodec`/`CCodec` user of `c2.android.raw.decoder` at boot, software raw decoder concurrency, `C2AllocatorIon` block-pool allocation/`ION_IOC_MAP`/`ION_IOC_FREE` on this 32-bit kernel, and `libcodec2_vndk.so` offset `0x84000`.
2. **Build a real debuggable image if permissive/debug is needed.** `ALLOW_PERMISSIVE_SELINUX` is only 1 when the product is `debuggable`; this build's active props are `user` because `product/etc/build.prop` / `system_ext/etc/build.prop` override `ro.build.type=user` and `ro.adb.secure=1`. Fixing those overrides (and producing `userdebug`/`eng`) would make `androidboot.selinux=permissive` effective; on the current image it is ignored. Do not expect cmdline-only permissive tests to change behavior.
3. **Early logcat recipe for future `user` builds (verified twice):** preload the host key into `/data/misc/adb/adb_keys` and ensure `persist.sys.usb.config=adb` is active (temporarily appending it to `system/build.prop` worked; it is not persisted in `/data/property/persistent_properties` after restoring build.prop). This gives ADB within ~10–20 s of boot and captures the crash window.
4. **Because `adbd` itself crashes in the crash wave, host-side logcat stops at the crash instant.** For future tests consider a duplicated on-device capture that survives adbd (for example serial console ttySAC2 or a logger writing to persistent storage/pstore) so the libc `Fatal signal` lines of the full crash wave can be collected; also consider setting `tombstoned`/dropbox limits so system_server tombstones are not lost.
5. **Investigate the audioserver / zygote-child crash loops separately** if they persist after the Codec2 issue is fixed: 44 `audioserver` tombstones in `AudioFlinger::onFirstRef()+560`, and zygote forks dying in linker `__dl_soinfo::get_soname()`.

## 9. Artifact index

All paths are relative to the bundle root (`crdroid_dev_bundle_2026-12-29_permissive_attempt/`):

- `REPORT_2026-12-29_permissive_attempt.md` — this report.
- `README.md` — short bundle overview.
- `01_evidence/boot_cmdline_patch_summary.txt` — BOOT backup/patch/restore hashes and changed byte range.
- `01_evidence/restore/restore_verification.txt` — restore readback evidence for BOOT and `system/build.prop`.
- `01_evidence/props/` — original and temporary `system_build.prop`; `product_build.prop`; `system_ext_build.prop`.
- `01_evidence/boot_a/` — `last_kmsg_boot_a.txt` (1,279 lines), tombstone files (including the `system_server` temp tombstone), dropbox files (system_server proto gz, two zygote-child tombstones, etc.), `persistent_properties.bin`.
- `01_evidence/boot_a/last_kmsg_boot_a_excerpt.txt` — kernel-log counts and tail.
- `01_evidence/boot_b/` — `logcat_stream_1_20261229_144058.txt` (13,802 lines), `logcat_dump_1_20261229_144058.txt`, `watch.log`, `status.log`, `snapshots/`, `last_kmsg_boot_b.txt` (1,170 lines), `tombstones/`, `dropbox/`, `persistent_properties.bin`.
- `01_evidence/boot_b/enforcement_evidence.txt` — active props, AVC counts, AOSP compile-flag note.
- `01_evidence/boot_b/codec_sequence_excerpt.txt` — verbatim Codec2/ION/crash excerpt.
- `01_evidence/boot_b/last_kmsg_boot_b_excerpt.txt` — kernel-log counts by service and tail.
- `MANIFEST.txt`, `SHA256SUMS.txt` — file sizes and SHA-256 checksums.
