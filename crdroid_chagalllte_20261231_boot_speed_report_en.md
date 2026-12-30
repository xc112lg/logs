# crDroid 13.2 (Android 17 / SDK 37) on SM-T805 `chagalllte` - long boot time: root cause and verified fix

Report date: 2026-12-31 (device clock is UTC; boot tests were run on 2026-12-30 UTC).
Build under test: crDroid 13.2 `chagalllte`, build dated 2026-12-27, build type `eng`, `ro.debuggable=1`, 32-bit `zygote32`.
This is a new standalone report. Earlier reports and bundles (27, 28, 29, diag, permissive, usability) were not modified. No `/data` format was performed.

## 1. Executive summary

**The dominant cause of the ~7.5-8.5 minute boot is the debug/eng ART runtime configuration, not a hang in zygote, SetupWizard or the phone process.**

The ROM runs the debug ART runtime (`persist.sys.dalvik.vm.lib.2=libartd.so`) with CheckJNI enabled (`ro.kernel.android.checkjni=1`) and `dalvik.vm.lockprof.threshold=500` on an `eng`/debuggable build. On the same data partition, with no `/data` format and no app changes, I temporarily changed only:

- `/system/build.prop`: `ro.kernel.android.checkjni=1` -> `0`
- `/vendor/build.prop`: `persist.sys.dalvik.vm.lib.2=libartd.so` -> `libart.so`
- `setprop persist.sys.dalvik.vm.lib.2 libart.so`

After one reboot (Boot 3):

| Metric | Boot 2 (eng / libartd / CheckJNI=1) | Boot 3 (libart.so / CheckJNI=0) | Change |
|---|---:|---:|---:|
| `bootanim` stop (`wm_boot_animation_done`) | 394.935 s | 92.739 s | **4.26x faster** (-76.5%) |
| `sys.boot_completed=1` observed | ~442-443 s | 96.35 s | **~4.6x faster** (-78%) |
| `BOOT_COMPLETED` broadcast | 443.694 s | 100.479 s | **4.42x faster** (-77.4%) |
| `boot_progress_start` -> `preload_start` | 62.756 s | 14.436 s | **4.35x faster** |
| ART preload (`preload_start` -> `preload_end`) | 37.106 s | 7.562 s | **4.91x faster** |
| `preload_end` -> `system_run` | 9.427 s | 2.548 s | 3.70x faster |
| PMS ready (`boot_progress_pms_ready`) | 185.688 s | 49.779 s | 3.73x faster |
| AMS ready (`boot_progress_ams_ready`) | 262.040 s | 63.254 s | 4.14x faster |
| Screen enabled (`boot_progress_enable_screen`) | 293.913 s | 70.426 s | 4.17x faster |
| Screen enabled -> bootanim done | 101.022 s | 22.313 s | 4.53x faster |

Boot 1 (first boot on 2026-12-27 eng build) had the same slow early timeline and was slower still because SystemUI crashed once (456.607 s to bootanim stop).

Post-change verification: zygote `/proc/<pid>/maps` maps `/apex/com.android.art/lib/libart.so` (not `libartd.so`), `getprop ro.kernel.android.checkjni` = `0`, `getprop persist.sys.dalvik.vm.lib.2` = `libart.so`; the crash buffer was empty in Boot 3 and SystemUI did not restart.

Caveats:
- This is one A/B reboot after the change (deliberately not repeated to limit reboot tests). All boot milestones moved consistently and dramatically.
- Two related debug switches were changed together (debug ART -> release ART, CheckJNI on -> off). This proves the eng/debug runtime configuration is the cause, but does not apportion the gain separately between `libartd.so` and CheckJNI.
- The changes are temporary on-device edits to build.prop files plus a persistent property; they are not a fix in ROM source. They are documented with backups and revert steps in section 7. The device is currently left on the fast configuration.

## 2. Test setup

- Device: Samsung SM-T805 `chagalllte`, 32-bit ARM, `ro.zygote=zygote32`, 3 GB RAM class hardware, charger connected throughout.
- ROM: crDroid 13.2, Android 17 (SDK 37), build 2026-12-27, `ro.build.type=eng`, `ro.debuggable=1`.
- Boot 1: first boot of the 2026-12-27 build, original configuration (02:42:58 UTC origin from boot event timestamps).
- Boot 2: plain reboot after the usability session (03:22:24 UTC origin). Runtime bind-mount radio patch and `ro.radio.noril=1` were lost because they were non-persistent; screen/SetupWizard/disabled-package state persisted. `com.android.phone` was uninstalled for user 0, then restarted at `BOOT_COMPLETED` anyway (see section 6).
- Boot 3: test reboot at about 03:38:27 UTC (03:38:39.649 UTC origin). Battery was 38% with charger connected (`sec-charger: Charging`, 480 mA; the battery fuel-gauge status alternated between Charging and Discharging due to load/heat; capacity dropped to 37% by end of boot). No `/data` format. Only the build.prop edits and persistent property from section 1 were applied before reboot.
- Boot 1/2/3 share the same `/data`; no app installation/removal was needed for the boot test. `/vendor` is not a separate mount on this device (`mount -o remount,rw /vendor` reports `/vendor not in /proc/mounts`); both `/system/build.prop` and `/vendor/build.prop` live on the remounted root filesystem.

Relevant properties observed on this build:

```
ro.build.type=eng
ro.debuggable=1
ro.kernel.android.checkjni=1 (original) / 0 (after experiment)
persist.sys.dalvik.vm.lib.2=libartd.so (original) / libart.so (after experiment)
dalvik.vm.lockprof.threshold=500
dalvik.vm.usejit=true
pm.dexopt.first-boot=verify
pm.dexopt.post-boot=verify
pm.dexopt.bg-dexopt=speed-profile
dalvik.vm.disable-odrefresh=true
dalvik.vm.disable-art-service-dexopt=true
```

Before the experiment, the running zygote (pid 3374) mapped `/apex/com.android.art/lib/libartd.so`. After it, the running zygote (pid 3376) maps `/apex/com.android.art/lib/libart.so` (see `boot3_maps_zygote_libart_excerpt.txt`).

SystemUI dexopt state is unchanged by the experiment: `run-from-apk` (`boot3_dexopt_evidence.txt`), so the Boot 3 speedup is not caused by dexopt/AOT compiling apps.

## 3. Measured boot timelines

All values are uptime milliseconds recorded by `logcat -b events` (`boot_progress_*`, `sf_stop_bootanim`, `wm_boot_animation_done`), unless marked otherwise. "Origin" is the derived kernel boot time (event timestamp minus uptime).

| Milestone | Boot 1 (eng) | Boot 2 (eng) | Boot 3 (fixed) |
|---|---:|---:|---:|
| Boot origin (UTC) | 02:42:58.322 | 03:22:24.282 | 03:38:39.649 |
| `boot_progress_start` | 13,771 | 14,008 | 12,517 |
| `boot_progress_preload_start` | 76,594 | 76,764 | 26,953 |
| `boot_progress_preload_end` | 113,894 | 113,870 | 34,515 |
| `boot_progress_system_run` | 123,209 | 123,297 | 37,063 |
| `boot_progress_pms_start` | 131,737 | 132,033 | 39,217 |
| `boot_progress_pms_system_scan_start` | 144,921 | 145,371 | 42,041 |
| `boot_progress_pms_data_scan_start` | 176,414 | 175,970 | 47,785 |
| `boot_progress_pms_scan_end` | 176,717 | 176,262 | 47,837 |
| `boot_progress_pms_ready` | 186,437 | 185,688 | 49,779 |
| `boot_progress_ams_ready` | 261,582 | 262,040 | 63,254 |
| `boot_progress_enable_screen` | 296,853 | 293,913 | 70,426 |
| `sf_stop_bootanim` | 456,606 | 394,934 | 92,738 |
| `wm_boot_animation_done` | 456,607 | 394,935 | 92,739 |
| `am_user_state_changed [0,3]` | 498,348 | 442,273 | 99,437 |
| `BOOT_COMPLETED` broadcast | 502,344 | 443,694 | 100,479 |

Derived phase durations (seconds):

| Phase | Boot 1 | Boot 2 | Boot 3 |
|---|---:|---:|---:|
| `boot_progress_start` -> `preload_start` | 62.823 | 62.756 | 14.436 |
| ART preload (`preload_start` -> `preload_end`) | 37.300 | 37.106 | 7.562 |
| `preload_end` -> `system_run` | 9.315 | 9.427 | 2.548 |
| `system_run` -> `pms_start` | 8.528 | 8.736 | 2.154 |
| `pms_start` -> `pms_ready` | 54.700 | 53.655 | 10.562 |
| `pms_ready` -> `ams_ready` | 75.145 | 76.352 | 13.475 |
| `ams_ready` -> `enable_screen` | 35.271 | 31.873 | 7.172 |
| `enable_screen` -> `bootanim` done | 159.754 | 101.022 | 22.313 |
| `boot_progress_start` -> `bootanim` done | 442.836 | 380.927 | 80.222 |
| `bootanim` done -> `BOOT_COMPLETED` | 45.737 | 48.759 | 7.740 |
| `boot_progress_start` -> `BOOT_COMPLETED` | 488.573 | 429.686 | 87.962 |

`sys.boot_completed=1` was additionally observed by polling:
- Boot 3: uptime 96.35 s (`boot3_reboot_monitor.txt`), collapsing to 1 at 03:40:16 UTC (device clock).
- Boot 2: ~442-443 s (03:29:47 UTC, prior live observation); `BOOT_COMPLETED` broadcast at 03:29:47.976 (443.694 s from origin).
- Boot 1: exact property polling time was not captured; `BOOT_COMPLETED` broadcast at 502.344 s, user state 3 at 498.348 s.

Full generated table: `boot_timeline_comparison.txt`; script: `make_boot_timeline.py`.

## 4. What the data shows about the "63 second zygote gap"

Boot 1 and Boot 2 reproduce the same early timeline almost to the millisecond:
- `boot_progress_start` ~14.0-13.8 s
- `preload_start` ~76.6-76.8 s (gap of ~62.8 s)
- `preload_end` ~113.9 s (preload of ~37.3 s)
- `system_run` ~123.3 s
- `pms_ready` ~186 s
- `ams_ready` ~262 s
- `enable_screen` ~294-297 s

This is not a random timeout or a phone/SetupWizard side effect. After switching to release ART and disabling CheckJNI, the same gap shrinks from **62.8 s to 14.4 s** (4.35x) and the preload phase from **37.3 s to 7.6 s** (4.9x), with every later phase shrinking by 3.7-4.5x as well. Therefore the gap is CPU/runtime work inside the zygote/ART startup path under the debug runtime (ZygoteInit/ART initialization and class loading before and during preload), not a fixed sleep or binder hang.

I did not instrument the internals of `ZygoteInit` to split the remaining 14.4 s before `preload_start` into individual sub-steps; that exact sub-breakdown remains unproven. What is proven is that the debug runtime dominates it and that changing the runtime configuration removes about 77-80% of the total boot time.

## 5. Late boot and post-boot load

Before the fix, late boot was CPU-saturated for minutes: `system_server`, SystemUI, Launcher3 and Settings were all heavily loaded on the debug ART runtime; `enable_screen` -> `bootanim` done took 101 s in Boot 2 and 160 s in Boot 1 (Boot 1 added a SystemUI crash/restart).

After the fix, Boot 3 reaches `bootanim` stop in 92.7 s and `BOOT_COMPLETED` in 100.5 s, but CPU is still busy right after boot:
- `boot3_top.txt` (uptime ~115.7 s): `system_server` 111%, SystemUI 101%, Launcher3 61%, Settings 16.6%, media provider 23.5%, load average 11.77, thermal zone 92 C.
- `boot3_state_late.txt` (uptime ~252.8 s): load average 4.00, thermal zone 46 C, battery 37% discharging/charger charging.

SystemUI/Launcher are still using the interpreter/JIT because the package dexopt state is `run-from-apk`:
```
Dexopt state:
  [com.android.systemui]
    path: /system/system_ext/priv-app/SystemUI/SystemUI.apk
      arm: [status=run-from-apk] [reason=unknown] [primary-abi]
```
with the build setting `pm.dexopt.first-boot=verify` and `dalvik.vm.disable-odrefresh=true`, `dalvik.vm.disable-art-service-dexopt=true`. This is the next optimization target after the debug runtime is removed: residual CPU/heat after boot is likely dominated by verifying/JITing unoptimized app code. This is a hypothesis for the next build, not separately A/B-tested here.

## 6. Other defects observed in the same boots (separate from boot time)

These are already documented in earlier reports and were not changed by this experiment; listing them here so the boot fix is not confused with them.

1. **`com.android.phone` starts again after reboot despite being uninstalled for user 0.**
   - Boot 2: `dumpsys package` showed `installed=false`, `stopped=true`, `enabled=0`, but ActivityManager still started `com.android.phone` at `BOOT_COMPLETED` as a persistent app (`am_proc_start ... com.android.phone,added application`, pid 10059).
   - Boot 3: same behavior - `am_proc_start: [0,5214,1001,com.android.phone,added application,com.android.phone]` at 03:40:19.737, `am_proc_bound` at 03:40:20.416.
   - In Boot 1/Boot 2 (and before the experiment) the phone process later ANR'd ("failed to complete startup") and restarted. In Boot 3 the faster boot/less CPU load let it stay alive longer: at 03:44:44 UTC (uptime 365 s) pid 5214 was still running and the ANR count was unchanged at 24 (`boot3_state_final.txt`), but the radio is still broken and the process still auto-started despite being uninstalled for user 0. The runtime radio workaround from the usability report is lost on every reboot. Need ROM fix: do not auto-start the persistent phone process when it is uninstalled/disabled for user 0, or fix radio startup; consider not marking it persistent/starting at boot until telephony is functional.

2. **SystemUI crash in Boot 1 (telephony-related), not present in Boot 2/3.**
   - Boot 1 at 02:48:47: `java.lang.NullPointerException: Attempt to invoke interface method 'java.lang.Object kotlinx.coroutines.flow.Flow.collect(...)' on a null object reference` at `DeviceBasedSatelliteRepositoryImpl.kt:302`; SystemUI restarted at 02:48:48.
   - Boot 3 `cmd package dump com.android.systemui` still keeps this as historical exit info (timestamp 2026-12-30 02:48:47.816, pid 6269), but Boot 3 crash buffer is empty and SystemUI pid 4330 never restarted. Guard against missing telephony/radio in `DeviceBasedSatelliteRepositoryImpl`.

3. **Radio HIDL/AIDL defects** (details in earlier reports): `libril-samsung.so` registers `IRadio/slot1-backend` while the legacy wrapper waits for `IRadio/slot1`, and `android.hardware.radio.config.IRadioConfig/default` is missing. In every boot the radio wrapper waits/fails; this is why the phone process cannot complete startup. These still need vendor/ROM fixes.

## 7. Temporary on-device changes and how to revert

Applied on 2026-12-30 UTC before Boot 3, using root adb on the eng build:

```
# backups (on device)
cp /system/build.prop /data/local/tmp/build.prop.orig
cp /vendor/build.prop /data/local/tmp/vendor_build.prop.orig

# edits
mount -o remount,rw /
sed 's/^ro.kernel.android.checkjni=1$/ro.kernel.android.checkjni=0/' /system/build.prop > /data/local/tmp/build.prop.new
cat /data/local/tmp/build.prop.new > /system/build.prop
sed 's/^persist.sys.dalvik.vm.lib.2=libartd.so$/persist.sys.dalvik.vm.lib.2=libart.so/' /vendor/build.prop > /data/local/tmp/vendor.build.prop.new
cat /data/local/tmp/vendor.build.prop.new > /vendor/build.prop
mount -o remount,ro /
setprop persist.sys.dalvik.vm.lib.2 libart.so
sync
```

Hashes (SHA-256):
- `/system/build.prop` original `f3034df79344c84d903df6ed2cf70cbc135140cf2934295b5f3c7d17617568e8` -> new `085ea2511cf03e8e895b9ed06089d93cffcee04a918c8c369f84e82d391b432f`
- `/vendor/build.prop` original `39e4440aa88ab765975fffcb2996cbac68d62dd16d9e68ef01b297b5e41ce2c1` -> new `d45b66eed8e4082a149db8f9add223118b14c4f7bd147e14159a6a380ea71a6a`

Host copies of original and modified files are in the bundle (`system_build.prop.orig`, `system_build.prop.new`, `vendor_build.prop.orig`, `vendor_build.prop.new`); exact diffs are in `boot3_build_prop_changes.diff`. On-device backups are in `/data/local/tmp/build.prop.orig` and `/data/local/tmp/vendor_build.prop.orig`.

To restore the stock eng defaults on this device:
```
setprop persist.sys.dalvik.vm.lib.2 libartd.so
mount -o remount,rw /
cat /data/local/tmp/build.prop.orig > /system/build.prop
cat /data/local/tmp/vendor_build.prop.orig > /vendor/build.prop
mount -o remount,ro /
sync
reboot
```
Then boot time will return to the slow eng/debug ART behavior.

Important for the next build: flashing a new ROM replaces `/system/build.prop` and `/vendor/build.prop`, but the **persisted property in `/data`** (`persist.sys.dalvik.vm.lib.2`) survives unless changed. If the next build ships a user build (`libart.so` default), this is harmless; if it ships eng again and you want the stock debug runtime, run `setprop persist.sys.dalvik.vm.lib.2 libartd.so` (or restore build.prop first) before/after flashing.

Trade-offs of leaving the workaround active: CheckJNI and debug ART checks are disabled, so native/JNI bugs won't be caught by CheckJNI. `ro.debuggable=1` is unchanged, adb root still works, and no app data was touched. For a usable tablet pending the next build, the workaround is worthwhile; for debugging ART/JNI, revert to `libartd.so` + CheckJNI=1.

## 8. Recommendations for the ROM developer

1. **Do not ship/test this ROM as `eng` with debug ART + CheckJNI for normal boot.** Use a `user` build for SM-T805, or at minimum for userdebug/eng daily builds:
   - `persist.sys.dalvik.vm.lib.2=libart.so` (release ART runtime)
   - `ro.kernel.android.checkjni=0`
   - remove/disable `dalvik.vm.lockprof.threshold=500` when lock profiling is not needed
   The measured A/B on this build: 456.6 s -> 92.7 s to bootanim stop, ~443 s -> 96.4 s to `sys.boot_completed=1`.
2. **Fix the app dexopt/preopt configuration so SystemUI, Launcher3 and Settings are not `run-from-apk` on every boot.** Investigate why system apps have no odex/vdex and why `dalvik.vm.disable-odrefresh=true` and `dalvik.vm.disable-art-service-dexopt=true` are set while `pm.dexopt.first-boot=verify`/`post-boot=verify`. Precompiling (speed/speed-profile) these three apps, or enabling odrefresh/artd and bg-dexopt, should reduce residual post-boot CPU/heat (currently load ~11.8 and 92 C at ~116 s uptime even after the runtime fix).
3. **Fix the SystemUI telephony NPE** at `DeviceBasedSatelliteRepositoryImpl.kt:302` (Flow.collect on null), or guard the feature when telephony/radio is absent or broken.
4. **Fix radio bring-up**: AIDL/HIDL instance naming (`IRadio/slot1-backend` vs `IRadio/slot1`) and missing `android.hardware.radio.config.IRadioConfig/default` (see earlier reports/bundles for details).
5. **Do not auto-start the persistent `com.android.phone` when it is uninstalled/disabled for user 0** (or when the modem/radio stack is non-functional); today it restarts at `BOOT_COMPLETED` as "added application" and enters the "failed to complete startup" ANR/restart loop.
6. If `eng`/debuggable builds must remain for testing, at least document/provide a fast runtime toggle (or build variant) so users/testers are not stuck with multi-minute boots; keep the `ro.debuggable=1`/adb root convenience separate from the debug ART/CheckJNI performance penalty.

## 9. Evidence files in the bundle

All paths are relative to the bundle root. Raw files captured with PowerShell redirection may be UTF-16LE; `make_boot_timeline.py` handles both UTF-8 and UTF-16LE.

- `boot1_events.txt` - boot #1 event log (original slow baseline; includes SystemUI crash/restart and phone timings).
- `boot2_events.txt`, `boot2_events_end.txt`, `boot2_events_all_later.txt` - boot #2 event log and later snapshot with `BOOT_COMPLETED`.
- `boot2_reboot_monitor.txt`, `boot2_logcat_main.txt`, `boot2_props_dexopt.txt` - boot #2 polling log, main logcat and dexopt-related properties.
- `boot3_events.txt`, `boot3_events_later.txt`, `boot3_crash.txt`, `boot3_getprop.txt`, `boot3_window.txt` - boot #3 (fixed) event logs, crash buffer (empty), full props and window state.
- `boot3_reboot_monitor.txt` - boot #3 polling log, including `sys.boot_completed=1` at uptime 96.35 s.
- `boot3_maps_zygote.txt`, `boot3_maps_zygote_libart_excerpt.txt` - zygote memory maps proving `libart.so` is loaded after the change.
- `boot3_top.txt`, `boot3_state_late.txt`, `boot3_state_final.txt`, `boot3_events_final_check.txt` - post-fix CPU/load/thermal samples at ~116 s, ~253 s and ~365 s uptime, plus the late phone/ANR check.
- `boot3_dexopt_evidence.txt` - SystemUI `run-from-apk` dexopt state and historical Boot 1 crash record.
- `boot3_props_relevant.txt` - relevant build/runtime properties after the fix.
- `boot3_events_phone_crash_excerpt.txt` - phone persistent start in boot #3.
- `boot3_build_prop_changes.diff`, `system_build.prop.orig`, `system_build.prop.new`, `vendor_build.prop.orig`, `vendor_build.prop.new` - exact edits and restore material.
- `boot_timeline_comparison.txt`, `make_boot_timeline.py`, `make_diff_excerpts.py` - derived comparison table and scripts.
- `MANIFEST.txt` - file sizes and SHA-256 hashes of bundle contents.

## 10. Limitations / unproven items

- Boot 3 is a single post-change boot; no second confirmation reboot was performed (reboot tests were intentionally limited). The change is causal for this device/build in the tested configuration, but a clean user/userdebug build should be measured by the developer.
- `libart.so` vs CheckJNI contributions were not separated; both are debug-runtime overhead settings.
- The exact internal ZygoteInit/ART work within the remaining 14.4 s before `preload_start` was not profiled; the 62.8 s -> 14.4 s reduction is proven, the sub-step attribution is not.
- Residual post-boot CPU/heat reduction by precompiling SystemUI/Launcher3/Settings was not tested here; it is a recommendation based on their `run-from-apk` state and the build's disabled odrefresh/art service settings.
- Battery fuel-gauge status read Discharging (37-38%) while `sec-charger` reported Charging at 480 mA during the test; the charger was connected throughout, but this is not a clean battery-charge verification.
