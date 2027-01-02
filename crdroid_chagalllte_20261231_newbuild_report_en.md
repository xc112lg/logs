# chagalllte (SM-T805) new build verification - 2026-12-30 build: UI smoothness, crDroid Settings crashes, and boot observation

Report date: 2026-12-31 (device clock is UTC).
This is a new standalone report. Earlier reports and bundles (27, 28, 29, diag, permissive, usability, boot-speed) were not modified. No `/data` wipe, no system edits and no reboot were performed for this verification.

## 1. Build under test

- File: `crDroidAndroid-17.0-20261230-chagalllte-v13.2.zip`, 972,604,986 bytes, SHA-256 `e30127dd25e9f836178f59efa60e666347cb697a56591dc4f97b4c17d80d8b6d`.
- `ro.build.display.id`: `LineageOS 24 - Revived by eightscrow (CP2A.260605.016 userdebug)`
- `ro.build.date`: `Wed Dec 30 23:26:48 UTC 2026`
- `ro.build.version.release=17`, `ro.build.version.sdk=37`, `ro.zygote=zygote32`, kernel 3.4.
- `ro.build.type=user`, `ro.debuggable=0`, `ro.secure=1`. adb shell is uid 2000 (no root; `/proc/<zygote>/maps` is not readable, as expected on a user build).
- `persist.sys.dalvik.vm.lib.2=libart.so`; `ro.kernel.android.checkjni` is unset (off). The persistent prop left from the earlier boot-speed test already matches this build, so no reset was needed.
- Build fingerprint string is still `samsung/chagallltezh/chagalllte:6.0.1/MMB29K/T805ZHU1CQB1:user/release-keys`.

Note: despite the `userdebug` text in the display id, this is a `user` build: `ro.build.type=user`, `ro.debuggable=0`, no adb root.

## 2. Executive summary

1. **The debug/eng runtime problem from the previous build is gone.** The new build runs release ART (`libart.so`), CheckJNI is off, and the major UI apps are now precompiled (`status=speed`, `reason=prebuilt` for SystemUI, Launcher3 and Settings). This also explains why the old `run-from-apk` post-boot CPU burn is not reproduced.
2. **Launcher, Settings and crDroid Settings are now smooth in scroll tests:**
   - Launcher3: 2.96% janky frames, p50 12 ms, p90 23 ms.
   - Settings main screen: 1.34% janky frames, p50 12 ms, p90 19 ms, cold start ~1.98 s.
   - crDroid Settings root (`crDroidSettingsLayoutActivity`): 1.23% janky frames, p50 20 ms, p90 22 ms, cold start ~1.36 s.
3. **One major UI defect remains: entering most crDroid Settings sub-screens crashes Settings.** There are 16 `FATAL EXCEPTION` crashes of `com.android.settings` in the crash buffer between 12:53:31 and 13:01:58 UTC, all `ActivityNotFoundException` for activities in packages that are not installed in this build (`com.crdroid.themestore`, `com.crdroid.gamespace`, `com.libremobileos.sidebar`, `org.omnirom.omnijaws`). The crDroid Settings root page itself opens and scrolls fine; crashes happen when selecting individual preference entries.
4. **Remaining measurable micro-freezes are concentrated in the notification shade / quick settings.** On the same build:
   - First shade test (3 swipes): 36.13% janky frames, p50 27 ms, p90 109 ms, p95 150 ms.
   - Warm shade retest (5 swipes): 47.29% janky frames, p50 31 ms, p90 150 ms, p95 150 ms, 40 missed vsync, 50 slow UI-thread frames, 40 slow draw-command frames.
   - A quick A/B with `settings put global disable_window_blurs 1` lowered shade jank to 27.89% and p90 to 81 ms. The setting was restored to its original value `0` afterwards. This is a possible workaround on this SoC, not a clean isolated proof (frame counts differed), and it is not left enabled.
5. **Boot time was not measurable because the events buffer had already rolled over** by the time adb was enabled (uptime was already 1721 s; events log starts at 12:59:05 UTC). Process start times suggest SystemUI/Launcher appeared about 5 min 18 s after kernel boot, but this is only an inference and needs one measured reboot to confirm (see section 6).

## 3. Runtime / dexopt state

Relevant properties from `props_full.txt`:

```
ro.build.type=user
ro.debuggable=0
persist.sys.dalvik.vm.lib.2=libart.so
ro.zygote=zygote32
ro.kernel.android.checkjni (unset)
debug.renderengine.backend=skiaglthreaded
pm.dexopt.first-boot=verify
pm.dexopt.post-boot=verify
pm.dexopt.bg-dexopt=speed-profile
pm.dexopt.install=speed-profile
```

Dexopt state (`dexopt_states.txt`):

| Package | State | Reason | Location |
|---|---|---|---|
| `com.android.systemui` | `speed` | `prebuilt` | `/system/system_ext/priv-app/SystemUI/oat/arm/SystemUI.odex` |
| `com.android.launcher3` | `speed` | `prebuilt` | `/system/system_ext/priv-app/Launcher3QuickStep/oat/arm/Launcher3QuickStep.odex` |
| `com.android.settings` | `speed` | `prebuilt` | `/system/system_ext/priv-app/Settings/oat/arm/Settings.odex` |
| `org.lineageos.twelve` | `verify` | `prebuilt` | `/system/product/app/Twelve/oat/arm/Twelve.odex` |
| `org.lineageos.lineageparts` | `verify` | `prebuilt` | `/system/system_ext/priv-app/LineageParts/oat/arm/LineageParts.odex` |
| `org.lineageos.lineagesettings` | `verify` | `prebuilt` | `/system/system_ext/priv-app/LineageSettingsProvider/oat/arm/LineageSettingsProvider.odex` |
| `org.lineageos.settings.device` | `verify` | `prebuilt` | `/system/app/AdvancedDisplay/oat/arm/AdvancedDisplay.odex` |

The three main UI packages are AOT-compiled in the system image, so the previous `run-from-apk` state is fixed for them. The `verify` packages are not necessarily a problem; they were simply not part of this jank test.

## 4. UI smoothness measurements

Method: `adb shell input swipe` sequences, frames measured with `dumpsys gfxinfo <pkg> reset` before the interaction and read immediately after. Touch injection is via adb (not a physical finger), small sample sizes (3-5 swipes per run), single run per scenario unless noted. Jank percentages are from the modern `Janky frames` line; legacy numbers are in the raw files.

### 4.1 Passed / smooth

| Scenario | Cold start (`am start -W`) | Frames | Janky frames | p50 | p90 | p95 | p99 | Slow UI thread | Slow draw commands |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Launcher3 (workspace/drawer swipes) | - | 304 | 9 (2.96%) | 12 ms | 23 ms | 25 ms | 32 ms | 4 | 5 |
| Settings main screen scroll | 1976 ms | 224 | 3 (1.34%) | 12 ms | 19 ms | 22 ms | 34 ms | 2 | - |
| crDroid Settings root scroll (`Settings$crDroidSettingsLayoutActivity`) | 1356 ms | 406 | 5 (1.23%) | 20 ms | 22 ms | 25 ms | 32 ms | 3 | 4 |

This matches the user's observation that the old build was laggy; on the new build these three screens are objectively smooth (about 1-3% janky frames with p90 <= 23 ms). No lag-specific workaround is needed for them.

### 4.2 Still janky: notification shade / quick settings

SystemUI in the shade (two-pane tablet layout; screenshot `shade.png`):

| Run | Frames | Janky frames | Legacy janky | p50 | p90 | p95 | p99 | Missed vsync | Slow UI | Slow draw | Deadline missed |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| First test, 3 swipes | 119 | 43 (36.13%) | 50.42% | 27 ms | 109 ms | 150 ms | 150 ms | - | 38 | - | - |
| Warm retest, 5 swipes | 129 | 61 (47.29%) | 71.32% | 31 ms | 150 ms | 150 ms | 200 ms | 40 | 50 | 40 | 61 |
| Warm retest with `disable_window_blurs=1` (5 swipes) | 251 | 70 (27.89%) | 42.63% | 24 ms | 81 ms | 150 ms | - | 44 | 64 | 53 | 70 |

Raw detail for the warm retest (`gfx_sysui_retest.txt`): slow bitmap uploads 6, high input latency 118. Raw detail for the blur-off test (`gfx_sysui_blurs_off.txt`): 70/251 janky, p50 24 ms, p90 81 ms, p95 150 ms. The blur-off run rendered almost twice as many frames and still had similar absolute slow-frame counts, so treat the percentage/p90 improvement as suggestive rather than fully controlled. `settings get global disable_window_blurs` was returned to `0` after the test.

The system is otherwise mostly idle at the time of these tests: `top` showed ~360% idle of 400% CPU, `system_server` 3.3%, `surfaceflinger` 3.3%, `audioserver` 6.6%; load average was 3.6-4.1 (1 min) with thermal zone 51-62 C, battery 91% (`sec-charger: Charging`, fuel-gauge `Discharging`). So the shade jank is not simply general CPU saturation.

## 5. crDroid Settings crash regression

`crash.txt` (crash buffer) contains 16 fatal crashes of `com.android.settings` between 12:53:31.963 and 13:01:58.912 UTC. Every one is `android.content.ActivityNotFoundException: Unable to find explicit activity class {...}` thrown from `Instrumentation.checkStartActivityResult` via `SettingsBaseActivity.startActivityForResult`. The missing packages are absent (`pm path` returns nothing; see `missing_packages.txt`):

- `com.crdroid.themestore` (not installed)
- `com.crdroid.gamespace` (not installed)
- `com.libremobileos.sidebar` (not installed)
- `org.omnirom.omnijaws` (not installed)

Exact crash list (`crash_summary.txt`):

```
12-31 12:53:31.963 pid=4454  com.crdroid.themestore/com.crdroid.themestore.charging.ChargingAnimationsActivity
12-31 12:53:48.704 pid=9060  com.crdroid.themestore/com.crdroid.themestore.signal.SignalIconsActivity
12-31 12:54:46.660 pid=9329  com.crdroid.themestore/com.crdroid.themestore.battery.BatteryStylesActivity
12-31 12:55:06.230 pid=10202 com.crdroid.themestore/com.crdroid.themestore.battery.BatteryStylesActivity
12-31 12:56:02.208 pid=10378 org.omnirom.omnijaws/org.omnirom.omnijaws.SettingsActivity
12-31 12:56:32.941 pid=11155 com.crdroid.themestore/com.crdroid.themestore.clock.ClockStyleActivity
12-31 12:56:48.031 pid=11265 org.omnirom.omnijaws/org.omnirom.omnijaws.SettingsActivity
12-31 12:57:38.286 pid=11409 com.crdroid.themestore/com.crdroid.themestore.fonts.FontPickerActivity
12-31 12:57:58.686 pid=12036 com.crdroid.themestore/com.crdroid.themestore.fonts.FontPickerActivity
12-31 12:58:09.006 pid=12193 com.crdroid.themestore/com.crdroid.themestore.fonts.EmojiPickerActivity
12-31 12:58:26.438 pid=12304 com.crdroid.themestore/com.crdroid.themestore.iconpacks.IconPacksActivity
12-31 12:59:03.869 pid=12414 com.crdroid.themestore/com.crdroid.themestore.charging.ChargingAnimationsActivity
12-31 12:59:50.286 pid=12808 com.crdroid.gamespace/com.crdroid.gamespace.settings.SettingsActivity
12-31 13:00:06.339 pid=13290 com.libremobileos.sidebar/com.libremobileos.sidebar.ui.sidebar.SidebarSettingsActivity
12-31 13:01:45.380 pid=13465 com.crdroid.themestore/com.crdroid.themestore.signal.SignalIconsActivity
12-31 13:01:58.912 pid=14520 com.crdroid.themestore/com.crdroid.themestore.wifi.WifiIconsActivity
```

Also in the events log these appear as `am_crash` for `com.android.settings` with the same `ActivityNotFoundException`.

The crDroid Settings root page (`Settings$crDroidSettingsLayoutActivity`) itself launches in 1356 ms and scrolls at 1.23% janky frames, and its UI categories are present (status bar, quick settings, lock screen, buttons, interface, notifications, sound, misc, about crDroid). The crash happens when tapping entries that forward to the missing external packages. This is a build/packaging integration bug, not a performance problem:

- Either build and include `ThemeStore` (`com.crdroid.themestore`), `GameSpace` (`com.crdroid.gamespace`), `Sidebar` (`com.libremobileos.sidebar`) and the weather provider (`org.omnirom.omnijaws`) with the exact activity names Settings expects,
- or remove those preference entries from the Settings/crDroid Settings dashboard in this build,
- and defensively check `resolveActivity()` / catch `ActivityNotFoundException` around those preference intents so Settings does not crash.

## 6. Boot observation (incomplete, needs a measured reboot)

No boot timeline was captured on this build because adb was only enabled after boot and the events/main buffers had rolled over:

- At 13:12:53 UTC uptime was 1721.64 s, putting kernel boot origin at approximately **12:44:11 UTC**.
- Earliest retained event in `events.txt`: 12:59:05.880 UTC (no `boot_progress_*` or `BOOT_COMPLETED` left).
- Earliest retained main log (`main.txt`): 13:04:26 UTC.
- Current processes at 13:16:59 UTC: `surfaceflinger` pid 3431 elapsed 32:32, `system_server` pid 3644 elapsed 32:23, `com.android.phone` pid 4436 elapsed 31:46, `com.android.launcher3` pid 7232 elapsed 27:30, `com.android.systemui` pid 7319 elapsed 27:26 (see `ps_all.txt`).

Subtracting elapsed times gives approximate process start times of 12:45:13 for phone and 12:49:29-12:49:33 for Launcher3 and SystemUI, i.e. **about 5 min 18 s after kernel boot**. That could mean this first boot after flashing took ~5 minutes (package scan/first-boot work), or those two processes were restarted/started late for another reason; there is no retained log to decide. It does not by itself match the ~96 s boot previously measured on the old build with the release-ART workaround, so a single measured reboot is recommended before claiming boot speed on this build (only after checking charger/battery and with approval).

`ro.build.type=user`, release ART, precompiled core apps and no CheckJNI are all present, which removes the known debug-runtime cause; but the actual new-build boot time remains unverified.

## 7. Telephony / phone process (brief)

- `com.android.phone` pid 4436 started around 12:45:13 and was still the same pid at 13:16:59 (31:46 elapsed). No phone crash and no `am_anr` for phone appear in the retained buffers (events start 12:59:05; crash buffer starts 12:53:31). The persistent ANR/restart loop from the old build was **not observed during ~32 minutes uptime**.
- However `gsm.sim.state=ABSENT`, `gsm.operator.alpha` empty, `gsm.network.type=Unknown`, and the shade shows "Только экстренные вызовы" / mobile data "Функция недоступна". Radio/modem functionality therefore cannot be validated without a SIM/radio test.
- Old `ro.radio.noril` is not set in this build (prop absent in `props_full.txt`).

## 8. Recommendations to the developer

1. **Fix the crDroid Settings integration crash first.** Include the missing packages/activities or strip the corresponding preference XML entries, and guard the launches. 16 Settings crashes in 8.5 minutes is the most visible regression remaining.
2. **Profile the notification shade / quick settings on this tablet.** Launcher and Settings are smooth now, but shade swipes still miss 36-47% of frames with 40 missed vsyncs and 50 slow UI-thread frames. Try a Perfetto/systrace of shade expansion on SM-T805; check shade blur/complexity and consider defaulting `disable_window_blurs=1` (quick test showed improvement 47.3% -> 27.9% janky and p90 150 -> 81 ms; not left enabled).
3. **Measure a fresh boot with events captured early.** Enable adb/USB debugging before rebooting, or capture `logcat -b events` immediately after boot, to get `boot_progress_*`, `sf_stop_bootanim`, `wm_boot_animation_done`, `sys.boot_completed`. Compare first boot after flash vs second boot. (Not done in this session; no reboot was performed.)
4. **Optional:** AOT-compile remaining `verify` system apps if user-visible jank shows up (Twelve, LineageParts, LineageSettingsProvider, AdvancedDisplay), or rely on `pm.dexopt.bg-dexopt=speed-profile`.
5. **Telephony:** verify with a SIM inserted; the phone process no longer loops in the observed window, but SIM is absent so radio success is unproven.

## 9. Device modifications made during this verification

- None to `/system`, `/vendor` or `/data`.
- Temporary global setting `disable_window_blurs` was set `1` for one A/B shade test and then restored to `0` (verified by `settings get global disable_window_blurs`).
- No reboot, no `/data` format.

## 10. Bundle contents (all paths relative to bundle root)

- `props.txt`, `props_full.txt` - key properties and full `getprop` dump from the new build.
- `dexopt_states.txt` - dexopt state for SystemUI, Launcher3, Settings, Twelve, LineageParts, LineageSettingsProvider, AdvancedDisplay.
- `crash.txt`, `crash_summary.txt`, `events.txt` - crash buffer (16 Settings crashes), parsed crash list, retained events log.
- `missing_packages.txt` - `pm path` results for the four missing packages.
- `gfx_launcher_raw.txt`, `gfx_settings_raw.txt`, `gfx_crdroid_raw.txt` - raw `dumpsys gfxinfo` for the smooth scenarios.
- `gfx_sysui_raw.txt`, `gfx_sysui_retest.txt`, `gfx_sysui_blurs_off.txt` - raw `dumpsys gfxinfo` for the shade tests (including blur-off A/B).
- `settings_start.txt`, `crdroid_start.txt` - `am start -W` cold-start output for Settings and crDroid Settings root.
- `ui_crdroid.xml`, `ui_settings.xml`, `ui_shade.xml`, `shade.png` - UI hierarchy dumps and shade screenshot.
- `top.txt`, `ps_all.txt`, `state_final.txt` - CPU/memory snapshot, process elapsed times, final state.
- `settings_global.txt`, `settings_secure.txt`, `settings_system.txt` - settings snapshots (contains `disable_window_blurs=0` after restore).
- `packages_system.txt`, `packages_third_party.txt` - installed packages.
- `crdroid_chagalllte_20261231_newbuild_report_en.md` - this report.
- `MANIFEST.txt` - SHA-256 and sizes of bundle files.

## 11. Limitations

- Shade measurements are from adb-injected swipes (3-5 swipes per run), single run per configuration; no Perfetto/systrace was captured.
- `disable_window_blurs` A/B differed in rendered frame count (129 vs 251), so the improvement is suggestive, not a controlled proof.
- Boot time on this build was not captured because the logs rolled over before adb access; the ~5 min gap from process elapsed times is an inference and could include first-boot/first-unlock effects.
- No SIM is present, so telephony could not be functionally tested even though the phone process stayed up.
- The build identifies itself as "LineageOS 24 - Revived by eightscrow ... userdebug" while `ro.build.type=user`; the report uses the actual runtime properties.
