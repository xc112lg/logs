# crDroid 13.2 (Android 17 / SDK 37) SM-T805 `chagalllte` — usability / load / heat investigation

**Report date:** 2026-12-30 (device clock, UTC; host local = UTC+3)
**Device:** Samsung SM-T805 (`chagalllte`, Exynos 5420, 32-bit ARM), serial `3204126debef813f`
**Build under test:** 2026-12-27 `eng` build, `ro.build.type=eng`, `ro.boot.selinux=permissive`, Android 17 / SDK 37
**Boot/kernel:** `3.4.113-revived-g6b48d0ff-dirty` (from earlier session; `uname -r` not re-captured here)
**Vendor fingerprint (as reported):** `samsung/chagallltezh/chagalllte:6.0.1/MMB29K/T805ZHU1CQB1:user/release-keys`

> This is a **new, standalone report**. No earlier report or bundle was modified.

---

## 1. Executive summary

The 2026-12-27 `eng` build reached Launcher, but the tablet was barely usable: load average 6–20, SoC 92–96 °C, UI hitches of many seconds. The dominant cause was **not** general slowness of the old SoC:

1. `com.android.phone` is persistent and its startup blocks on a radio HAL that never becomes available.
2. When it times out (~150 s), system_server declares `Process ... failed to complete startup` (ANR), dumps stacks of all processes (eng/debug build), kills and restarts the phone process. This repeats forever and keeps 4× Cortex-A15 saturated and hot.

Two distinct defects in the radio stack were proven on-device:

- **Defect A — HIDL service name mismatch:** `libril-samsung.so` (loaded by `rild-samsung`) registers `android.hardware.radio@1.0::IRadio/slot1-backend`, while LineageOS' `android.hardware.radio@1.4-service.legacy` looks for `@1.0::IRadio/slot1`. The wrapper loops forever; `@1.4::IRadio/slot1` is never registered; `com.android.phone` blocks in `RIL.getRadioProxy()` → `V1_4::IRadio.getService()`.
  - Proven by a reversible runtime bind-mount patch of `libril-samsung.so` (NUL the `-backend` suffix): the wrapper immediately registered `@1.0 … @1.4::IRadio/slot1`.
- **Defect B — missing AIDL radio config HAL:** after Defect A is worked around, `com.android.phone` advances and blocks in `RadioConfig.updateRadioConfigProxy()` → `ServiceManager.waitForDeclaredService("android.hardware.radio.config.IRadioConfig/default")`. The service is declared in `/vendor/etc/vintf/manifest.xml` but **no implementation/init service exists**; init rejects `ctl.interface_start` with `PROP_ERROR_HANDLE_CONTROL_MESSAGE (0x20)`. Phone would ANR again at the same ~150 s cadence.

**Mitigation applied on-device (current boot):** `pm uninstall --user 0 com.android.phone` + `kill -9` of the blocked process. The process did **not** restart afterwards; ANR count froze at 23; temperature dropped from 92–96 °C to **60–77 °C** at idle/light use and load average fell from 6–20 to **~3–5** (active UI still heats it transiently, see §4). Telephony/calls/SMS/mobile data are unavailable until the ROM is fixed and the package restored. Wi-Fi/UI remain available.

**Not fixed (needs ROM build):** both radio defects above. The `libril-samsung.so` patch was a **runtime-only bind mount** and is gone after reboot; the package uninstall for user 0 persists in `/data`.

---

## 2. Timeline and evidence (device UTC)

### 2.1 Pre-mitigation: repeated phone startup ANR every ~150 s

From boot (~02:43:11 rild start; `sys.boot_completed=1` at ~02:51:25, uptime 507 s):

```
12-30 02:43:11.370  3522  3522 D RILC    : registerService: starting IRadio slot1-backend
02:43:11.397  3522  3522 D RILD    : RIL_Init RIL_register completed
02:43:11.421  3522  3522 D RIL_SAP : registerService: started ISap slot1 status 0
```
(`rild-samsung` pid 3522; loaded lib from `/proc/3522/maps`: `/system/vendor/lib/libril-samsung.so`)

The legacy wrapper (pid 3415, `android.hardware.radio@1.4-service.legacy`) logged once per second, never succeeding:

```
02:56:50.866  3415  3415 W HidlServiceManagement: Waited one second for android.hardware.radio@1.0::IRadio/slot1
02:56:50.871  3130  3130 I hwservicemanager: Since android.hardware.radio@1.0::IRadio/slot1 is not registered, trying to start it as a lazy HAL ...
02:56:50.904 14880 14880 W HidlServiceManagement: Waited one second for android.hardware.radio@1.4::IRadio/slot1
```

`lshal` before the patch had only `@1.0::IRadio/slot1-backend`, `@1.0::ISap/slot1`, `IOemHook/slot1`; `@1.4::IRadio/slot1` was absent.

Phone lifecycle events (continuously repeating; examples):

```
02:47:42.211  am_proc_start: [0,6623,1001,com.android.phone,added application,com.android.phone]
02:50:12.522  am_anr  : [0,6623,com.android.phone,820526669,Process ProcessRecord{7fb9bcd 6623:com.android.phone/1001} failed to complete startup]
02:50:13.899  am_kill : [0,6623,com.android.phone,-800,bg anr,93152]
02:50:14.205  am_proc_start: [0,9353,1001,com.android.phone,restart,com.android.phone]
02:52:44.515  am_anr  : [0,9353,... failed to complete startup]
...
03:04:53.438  am_anr  : [0,22590,... failed to complete startup]
03:07:24.573  am_anr  : [0,24859,... failed to complete startup]
03:07:25.402  am_proc_start: [0,25862,1001,com.android.phone,restart,com.android.phone]
```

ANR main-thread stack (`anr_waiting_ril14_main.txt` / `trace_phone_waiting_radioconfig.txt` lineage):

```
native: android::hardware::details::getRawServiceInternal
native: JHwBinder_native_getService
/system/framework/framework.jar: android.hardware.radio.V1_4.IRadio.getService
/system/framework/telephony-common.jar: com.android.internal.telephony.RIL.getRadioProxy
/system/framework/telephony-common.jar: com.android.internal.telephony.RIL.<init>
/system/framework/telephony-common.jar: com.android.internal.telephony.PhoneFactory.makeDefaultPhone
/system/framework/telephony-common.jar: com.android.internal.telephony.PhoneFactory.makeDefaultPhones
```

During this period: load average 6–20, `/sys/class/thermal/thermal_zone0/temp` 92–96 °C (92,000–96,000), top consumers `system_server`, `com.android.systemui`, `com.android.launcher3`; each ANR triggered full stack dumps (debug build) with corresponding CPU/IO spikes.

Earlier pre-existing usability blockers from the same session (also mitigated):
- Backlight was 10/255 with auto-brightness (`screen_brightness=10`, `screen_brightness_mode=1`) — screen looked black. Fixed with `settings put system screen_brightness_mode 0` and `screen_brightness 200`; hardware backlight reads `200 / 200`.
- `org.lineageos.setupwizard` was default HOME and spammed missing `com.google.android.setupwizard.partner` provider (603 errors in 800 log lines). Set `user_setup_complete=1`, `device_provisioned=1`, `pm disable-user --user 0 org.lineageos.setupwizard`, started HOME → `com.android.launcher3/.uioverrides.QuickstepLauncher`.

### 2.2 Defect A proof: runtime bind-mount patch of `libril-samsung.so`

Host analysis of `/system/vendor/lib/libril-samsung.so` (216,504 bytes, sha256 `8cca7b1c38549fd85958b149514cf93b4c1eb016c65f5e34846143e73a0dc5af`):
- contains literal `-backend` at file offset `0x10b1b` (context `... response\0-backend\0SapImpl::...`);
- disassembly/strings also show `ril_service_name_base`, `registerService: starting IRadio %s`.

Runtime experiment (not persisted to disk):
1. Patched copy: byte at `0x10b1b` changed from `'-'` (0x2D) to `0x00`, i.e. empty suffix instead of `-backend`; patched sha256 `68bfd0a43495aa77ebd8afe0a665b804794c5c41af5357817d25b8afc2338629`.
2. Pushed to `/data/local/tmp/libril-samsung.so`; `mount -o bind /data/local/tmp/libril-samsung.so /system/vendor/lib/libril-samsung.so` (adb root shell shares init's mount namespace `mnt:[4026531840]`).
3. `setprop ctl.restart vendor.ril-daemon` → rild pid 3522 → 23046.

Result (within 10 s):

```
03:03:46  lshal:
DM,FC Y android.hardware.radio.deprecated@1.0::IOemHook/slot1   23046
DM    Y android.hardware.radio@1.0::IRadio/slot1                3415
DM    Y android.hardware.radio@1.0::ISap/slot1                  23046
DM    Y android.hardware.radio@1.1::IRadio/slot1                3415
DM    Y android.hardware.radio@1.2::IRadio/slot1                3415
DM    Y android.hardware.radio@1.3::IRadio/slot1                3415
DM    Y android.hardware.radio@1.4::IRadio/slot1                3415
```
The legacy wrapper (pid 3415) stopped waiting and registered all versions; `com.android.phone` got past `RIL.getRadioProxy()` and started broadcasting/registering (`SmsApplication`, `ConnectivityService` requests etc.).

### 2.3 Defect B: missing `IRadioConfig/default`

After Defect A was worked around, the phone process (pid 22590 at 03:03:46) blocked in:

```
03:03:48.766 22590 22590 W libbinder.ServiceManagerCppClient: Waited one second for android.hardware.radio.config.IRadioConfig/default ...
03:03:50.797  3129 23552 W libc: Unable to set property "ctl.interface_start" to "aidl/android.hardware.radio.config.IRadioConfig/default": PROP_ERROR_HANDLE_CONTROL_MESSAGE (0x20)
...
```

Main-thread stack (`trace_phone_waiting_radioconfig.txt`):

```
android::CppBackendShim::waitForService
android_os_ServiceManager_waitForServiceNative
android.os.ServiceManager.waitForService
android.os.ServiceManager.waitForDeclaredService
com.android.internal.telephony.RadioConfig.updateRadioConfigProxy
com.android.internal.telephony.RadioConfig.getRadioConfigProxy
com.android.internal.telephony.RadioConfig.isSetPreferredDataCommandSupported
com.android.internal.telephony.data.PhoneSwitcher.updateHalCommandToUse
com.android.internal.telephony.data.PhoneSwitcher.<init>
```

Manifest declares it (`/vendor/etc/vintf/manifest.xml`):
```xml
<hal format="aidl">
    <name>android.hardware.radio.config</name>
    <fqname>IRadioConfig/default</fqname>
</hal>
```
but no service implements it: `service list` contains no `android.hardware.radio.config.IRadioConfig/default`; `/vendor/bin/hw` has no radio.config binary; no init rc references it.

Tested unsuccessful lead: `setprop ro.radio.noril 1` (at 03:02:22, before killing phone): phone process 22164 still blocked in `RIL.getRadioProxy()`; prop did not skip telephony initialization. It is a runtime `ro.*` prop and disappears on reboot.

### 2.4 Mitigation: uninstall phone package for user 0 + kill

```
03:07:36.892  pm_critical_info: System package com.android.phone uninstalled for user: 0 callingUid: 0
03:07:55.510  am_proc_died: [0,25862,com.android.phone,-800,0]   # after kill -9 25862
```
- `pm uninstall --user 0 com.android.phone` → `Success`.
- Process 25862 survived uninstall itself; after `kill -9 25862` it did **not** restart (`pidof com.android.phone` empty repeatedly; no `am_proc_start` for phone afterwards).
- `dumpsys package com.android.phone` → `User 0: ... installed=false ... stopped=true ...`.
- `pm list packages com.android.phone` no longer lists `package:com.android.phone` (only two RRO overlays); `pm list packages -u com.android.phone` still lists it (APK present in `/system/priv-app/TeleService/TeleService.apk`).
- `/data/anr` ANR count stayed at **23** from 03:08 through 03:12 (no new ANR files).
- `dumpsys activity processes` still shows a stale persistent ProcessRecord `*PERS* ... 0:com.android.phone/1001` with no PID, but no start attempts observed. (Risk note: behavior of this persistent record across the next reboot is not yet verified; `installed=false` should exclude it, but this needs one reboot to confirm.)

### 2.5 Load / temperature after mitigation

From monitor (`t1..t3`) and final checks:

| Time (UTC) | Uptime (s) | Load avg (1/5/15) | Temp (°C) | phone PID | ANR count | Focus |
|---|---:|---|---:|---|---:|---|
| 03:08:11 | ~1514 | 4.86 / 6.25 / 5.98 | 76 | none | 23 | (launcher earlier) |
| 03:08:56 | ~1558 | 3.89 / 5.82 / 5.85 | 60 | none | 23 | QuickstepLauncher |
| 03:10:04 | ~1627 | 3.83 / 5.29 / 5.66 | 81 | none | 23 | QuickstepLauncher |
| 03:11:00 | ~1682 | 3.33 / 4.92 / 5.51 | 71 | none | 23 | QuickstepLauncher |
| 03:11:56 | ~1738 | 2.91 / 4.52 / 5.34 | 70 | none | 23 | NotificationShade |
| 03:12:21 | ~1763 | 4.85 / 4.84 / 5.42 | 91 | none | — | active UI/Settings |
| 03:12:57 | ~1799 | 5.27 / 4.91 / 5.42 | 77 | none | — | active UI (top: system_server 60 %, systemui 48 %, launcher 45 %, settings 24 %) |

Observation: once the phone ANR loop is gone, idle/light-use temperature settles to 60–77 °C and load ~3–5. **Active UI use still pushes the SoC to ~91 °C transiently** on this 32-bit Exynos 5420 with the eng build (system_server/systemui/launcher/settings are the top consumers). That is a separate thermal/performance limitation of the old platform/eng build, not the ANR storm; it should be re-checked once the ROM fixes the radio stack and a userdebug/user build is available.

At end: battery 41 %, `Charging`, charger current 480 mA, backlight 200/200.

---

## 3. Exact device state changed (and revert)

| Change | Current value / mechanism | Revert |
|---|---|---|
| Brightness | `screen_brightness=200`, `screen_brightness_mode=0`; backlight 200/200 | `settings put system screen_brightness_mode 1` (or previous 10/1) |
| Setup wizard bypass | `user_setup_complete=1`, `device_provisioned=1`, `pm disable-user --user 0 org.lineageos.setupwizard`; HOME = `com.android.launcher3/.uioverrides.QuickstepLauncher` | `settings put secure user_setup_complete 0`, `settings put global device_provisioned 0`, `pm enable org.lineageos.setupwizard`, set HOME back |
| Disabled telephony/extra packages | `pm list packages -d`: `com.android.ons`, `org.lineageos.setupwizard`, `com.android.stk`, `com.android.nfc`, `com.android.mms.service`, `com.android.providers.telephony` | `pm enable <pkg>` (for user 0, as root) |
| Phone package | `pm uninstall --user 0 com.android.phone` → `installed=false`, `stopped=true`; APK still at `/system/priv-app/TeleService/TeleService.apk` | `cmd package install-existing --user 0 com.android.phone` then `pm enable com.android.phone` (check `pm list packages -d`) |
| libril-samsung patch | Runtime bind mount `/data/local/tmp/libril-samsung.so` (one byte at 0x10b1b changed) over `/system/vendor/lib/libril-samsung.so`; rild pid 23046 | `umount /system/vendor/lib/libril-samsung.so`; `setprop ctl.restart vendor.ril-daemon`. Original file on `/system` was **not modified**; disappears on reboot. |
| `ro.radio.noril` | Set to `1` at runtime at 03:02:22 | `ro.*` property resets on reboot; was ineffective anyway |

No `/data` wipe, no `/data` format, no changes to other reports/bundles. `/system/build.prop` and boot image were not modified in this session.

---

## 4. Working / not working (verified)

- **Working:** boot to Launcher, visible screen (backlight 200), launcher/SystemUI/Settings interaction, no phone ANR storm, ANR log frozen, load/temperature reduced as above.
- **Not working:** telephony stack — calls/SMS/mobile data/phone app cannot run because (a) package removed for user 0 as mitigation and (b) even when restored, phone will block on missing `IRadioConfig` and/or service-name mismatch (unless libril bind-mount is applied).
- **Not re-tested in this session:** Wi-Fi internet connectivity, Bluetooth, audio, camera. Wi-Fi service was active (`WifiNetworkFactory` accepting requests in logs) but no connectivity test was run.

---

## 5. Recommendations for the ROM developer

1. **Fix the RIL service naming mismatch (Defect A).**
   - `libril-samsung.so` (`/system/vendor/lib/libril-samsung.so`, built from Samsung RIL sources) appends `-backend` to the registered IRadio name (`/system/vendor/bin/hw/rild-samsung` loads it; `/proc/<pid>/maps` confirms path). `strings` shows `-backend` at 0x10b1b; `RILC` log `registerService: starting IRadio slot1-backend`.
   - LineageOS `hardware/lineage/interfaces/radio/1.4/legacy/service.cpp` does `V1_0::IRadio::getService("slot" + std::to_string(slotId))` and `registerAsService("slot"+...)`; it never finds the backend, loops forever at 1 Hz, and never registers `@1.4::IRadio/slot1`.
   - Options: build the wrapper to look for `slotN-backend` (and still register `slotN`), or stop appending `-backend` in `libril-samsung.so`; align `manifest.xml` (`@1.0::IRadio/slot1-backend` vs `@1.0::IRadio/slot1`) and the `.rc` interface declarations (`interface ... default` vs instance `slot1`).
   - Quick validation: bind-mount a one-byte-patched `libril-samsung.so` (patch script and binaries included) and restart `vendor.ril-daemon`; expected `lshal`: `@1.0..1.4::IRadio/slot1` registered by the legacy wrapper.

2. **Ship the AIDL radio config HAL (Defect B).**
   - `manifest.xml` declares `<hal format="aidl"><name>android.hardware.radio.config</name><fqname>IRadioConfig/default</fqname></hal>`, but no service/rc exists in the image. `init` cannot start it (`PROP_ERROR_HANDLE_CONTROL_MESSAGE 0x20`), and `com.android.phone` blocks in `ServiceManager.waitForDeclaredService(...)` inside `RadioConfig.updateRadioConfigProxy()` (called from `PhoneSwitcher`).
   - Add/build an `android.hardware.radio.config.IRadioConfig/default` implementation compatible with the Samsung RIL (or remove the manifest declaration **and** verify the HIDL `V1_3/V1_1::IRadioConfig.getService(true)` fallback in `RadioConfig.updateRadioConfigProxy()` does not block indefinitely; otherwise a HIDL radio.config service is also needed).

3. **Don't ship the eng/debug build as a daily driver.** With the debug configuration, every 150 s phone startup timeout triggers system-wide stack dumps, amplifying the load/heat by a large factor. A userdebug build with permissive SELinux support (fix the earlier `ALLOW_PERMISSIVE_SELINUX=0` product-props issue) is preferable for testing.

4. **Secondary usability defaults (independent of radio):** the boot default backlight 10/auto makes the screen look dead; and `org.lineageos.setupwizard` as default HOME spams `com.google.android.setupwizard.partner` provider errors on this build (missing partner provider). Consider fixing default brightness config and SetupWizard partner dependency or skipping the wizard for Wi-Fi tablets.

5. **Thermal:** after the ANR loop is removed, the platform still reaches ~91 °C under interactive Settings/Launcher use (load 4–5). Re-evaluate once a non-eng radio-working build exists.

---

## 6. Bundle contents (`crdroid_dev_bundle_2026-12-30_usability.zip`)

- `REPORT.md` (copy of this report)
- `device_state_final.txt`, `getprop_final.txt`, `top_procs_final.txt`, `disabled_packages.txt`, `phone_pkg_u.txt`, `dumpsys_package_phone.txt`
- `lshal_final.txt`, `radio_procs_final.txt`, `radio_init_rc_manifest.txt`
- `events_0255_prepatch.txt` (892 lines of `logcat -b events` pre-patch, phone ANRs/restarts)
- `logcat_prepatch_ril_excerpt.txt` (RILD/legacy wrapper "Waited one second…" lines)
- `logcat_postpatch_radioconfig_wait.txt` (post-patch phone waiting for `IRadioConfig/default`, `ctl.interface_start` failures)
- `events_uninstall_0307.txt`, `events_kill_after_uninstall.txt`, `events_final.txt`, `events_final_phone_check.txt`
- `anr_waiting_ril14_main.txt` (ANR main stack `RIL.getRadioProxy`), `anr_last_before_uninstall.txt` (ANR 03:07:24), `trace_phone_waiting_radioconfig.txt` (main stack in `ServiceManager.waitForDeclaredService`), `anr_dir_listing.txt`
- `libril-samsung.orig.so`, `libril-samsung.patched.so`, `make_patch.py`, `mounts_bind.txt`
- `screen_settings.png`, `screen_final_0311.png`
- `monitor_timeline.txt`, `logcat_final.txt`

All files are copies from the device or host captures made 2026-12-30 02:43–03:13 UTC during this session. See hashes in the delivery message.
