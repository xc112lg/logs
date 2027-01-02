# Wallpaper & style (ThemePicker) lag on the 2026-12-30 build - measurements and on-device AOT attempt

Report date: 2026-12-31 (device clock UTC).
Device: Samsung SM-T805 `chagalllte`, build `LineageOS 24 - Revived by eightscrow (CP2A.260605.016 userdebug)`, `ro.build.type=user`, `ro.debuggable=0`, Android 17 / SDK 37, 32-bit `zygote32`.
This is a new standalone addendum to `crdroid_chagalllte_20261231_newbuild_report_en.md`. Existing reports and bundles were not modified.

## 1. What "Wallpaper & style" is on this build

- Package: `com.android.wallpaper` (ThemePicker), APK `/system/system_ext/priv-app/ThemePicker/ThemePicker.apk`.
- Activity opened from Settings: `com.android.wallpaper/.picker.customization.ui.CustomizationPickerActivity` (alias `com.android.customization.picker.CustomizationPickerActivity`).
- Screen parts: large lock-screen preview + "Заблокированный экран"/"Главный экран" pager, wallpaper thumbnail carousel, "Ещё обои" (wallpaper picker), "Часы", "Быстрые действия", "Уведомления на заблокированном экране", "Ещё настройки заблокированного экрана".
- Before this session `com.android.wallpaper` was dexopted as `arm: [status=verify] [reason=prebuilt]`, location `/system/system_ext/priv-app/ThemePicker/oat/arm/ThemePicker.odex`. `com.android.wallpaper.livepicker` was also `verify/prebuilt`. `com.android.wallpaperbackup` was already `speed/prebuilt`.

## 2. What was done on device

No root is available on this `user` build. The only optimization applied is package AOT compilation via the shell package service, which stores the result in `/data/dalvik-cache` and does not modify `/system`:

```
cmd package compile -m speed -f com.android.wallpaper
# Success, 58.5 s
# arm: [status=speed] [reason=cmdline] [primary-abi]
# /data/dalvik-cache/arm/system@system_ext@priv-app@ThemePicker@ThemePicker.apk@classes.dex

cmd package compile -m speed -f com.android.wallpaper.livepicker
# Success, 4.0 s
# arm: [status=speed] [reason=cmdline] [primary-abi]
# /data/dalvik-cache/arm/system@priv-app@LiveWallpapersPicker@LiveWallpapersPicker.apk@classes.dex
```

`com.android.customization.themes` has a Dexopt state header but no APK path/code location (stub/themed package); `com.android.wallpaperbackup` was already `speed/prebuilt`. Compilation results persist across reboot in `/data/dalvik-cache` until the package/OTA changes.

Test settings were restored at the end and verified: `stay_on_while_plugged_in=0`, `disable_window_blurs=0`, `window_animation_scale=1.0`, `transition_animation_scale=1.0` (and `animator_duration_scale=null` currently). No other system, data or app changes were made.

## 3. Measurements

Method: `am start -W -S` cold-start timing; `dumpsys gfxinfo com.android.wallpaper reset` before an `adb shell input swipe` sequence and read immediately after. Screen was kept awake during the clean tests (`svc power stayon usb`, later restored). Touch is adb-injected; sample sizes are small (3 swipes, single run per configuration).

### 3.1 Cold start

| State | LaunchState | TotalTime | WaitTime | Source |
|---|---|---:|---:|---|
| Before AOT | COLD | 2223 ms | 2243 ms | `wallpaper_start2.txt` |
| After AOT | COLD | 2360 ms | 2377 ms | `wallpaper_start_aot.txt` |
| After AOT (awake, verified) | COLD | 2230 ms | 2252 ms | `wallpaper_start_awake.txt` |
| After AOT (with logcat) | COLD | 2504 ms | 2525 ms | `cold_start_logs.txt` |

There is no measurable cold-start gain from AOT: all values are ~2.2-2.5 s.

Logcat during the last cold start (`cold_start_logs.txt`):

- `ActivityTaskManager: Displayed com.android.wallpaper/.picker.customization.ui.CustomizationPickerActivity for user 0: +2s504ms`
- 20 `W droid.wallpaper: Unsupported class loader: ...PluginInstance$ClassLoaderFilter` lines during the first ~700 ms, with 4 clock plugin load callbacks (`PluginInstance[...]: Loaded plugin; running callbacks`, including `.GrowthClockProvider`).
- `E WallpaperXMLParser: Couldn't find wallpaper sky` (once, at 13:33:13.400, before the first frame).
- `ActivityTaskManager: Displayed ... +2s504ms` at 13:33:13.895.
- At 13:33:14.986-15.000 the app creates four preview `SurfaceView` surfaces, and at 13:33:15.010 (about 1.1 s after `Displayed`) it logs `Choreographer: Skipped 35 frames! The application may be doing too much work on its main thread.` Also `D ShapeIconViewBinder: Couldn't find resource com.android.camera2 for app icon preview`.

So most of the cold-start time is plugin/clock-provider initialization and wallpaper/preview loading, not dex2oat/class-loading of ThemePicker. The preview/shortcut surfaces are created after the first frame and stall the main thread for ~35 frames right after entry.

### 3.2 Smooth / OK scenarios after AOT

| Scenario | Frames | Janky | p50 | p90 | p95 | p99 | Missed vsync | Slow UI | Slow draw | Source |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| Root screen, mixed swipes before AOT (vertical page + preview pager) | 142 | 10 (7.04%) | 17 ms | 29 ms | 36 ms | 65 ms | 2 | 7 | 6 | `gfx_wall_first_raw.txt` |
| Root screen, same swipe sequence after AOT | 134 | 8 (5.97%) | 16 ms | 22 ms | 31 ms | 48 ms | 1 | 5 | 7 | `gfx_wall_after_aot_same.txt` |
| Wallpaper carousel, 3 swipes along thumbnail row, after AOT, screen awake | 129 | 2 (1.55%) | 16 ms | 21 ms | 25 ms | 27 ms | 0 | 1 | 2 | `gfx_carousel_clean.txt` |
| "Ещё обои" static page (4 up + 2 down swipes; page did not scroll because content fits) | 323 | 1 (0.31%) | 8 ms | 10 ms | 11 ms | 12 ms | 0 | 0 | 1 | `gfx_more_before.txt` |

The mixed-sequence comparison is close to noise (p90 29 -> 22 ms, small frame count). The carousel itself is smooth when the screen stays awake (1.55% janky, p90 21 ms, 0 missed vsync). There is no clean pre-AOT carousel baseline: an earlier carousel attempt ran while the 30 s screen timeout had locked the device, so its numbers are not comparable and are excluded.

### 3.3 Remaining lag: vertical scroll of the main "Обои и стиль" page

After AOT, cold-started the activity, waited 5 s, then swiped up 3 times in the right pane (`x=2100, y=1320 -> 500`, 300 ms each), screen awake:

| Run | Frames | Janky | p50 | p90 | p95 | p99 | Missed vsync | Slow UI | Slow draw | Slow bitmap uploads | Source |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| Normal (`disable_window_blurs=0`) | 25 | 9 (36.00%) | 18 ms | 117 ms | 129 ms | 129 ms | 3 | 7 | 8 | 2 | `gfx_scroll_x2100.txt` |
| Blur disabled (`disable_window_blurs=1`, then restored to 0) | 23 | 7 (30.43%) | 14 ms | 150 ms | 150 ms | 150 ms | 3 | 7 | 6 | not captured | `gfx_scroll_blurs_off.txt` |

The scroll action produces only ~25 frames, with frame spikes up to ~117-150 ms; both the UI thread and draw commands are slow, plus bitmap uploads. `dumpsys gfxinfo` shows the activity has 274 views / 326 kB of render nodes and the wallpaper preview is a large image in a collapsing header that resizes/crops while scrolling. Disabling window blurs does not fix the tail and makes p90 worse in this sample, so blur is not the cause.

The carousel is smooth; the visible lag is specifically the first vertical scroll/collapse of the big wallpaper preview on the root page (and the ~2.2-2.5 s + preview-load time when first entering the screen).

## 4. Assessment

- **AOT-compiling ThemePicker and LiveWallpapersPicker is done and persisted**, but it does not remove the visible lag on this screen. Dexopt was not the bottleneck; the app's own startup plugin init and the large preview layout/scaling on this 2560x1600 tablet are.
- The page is smooth at rest and the wallpaper carousel swipes at ~60 fps with almost no jank (1.55% janky). The remaining complaint is reproducible as main-page vertical scroll spikes (36% janky, p90 117 ms, p95 129 ms) and slow entry (~2.2-2.5 s plus preview load).
- No further user-space fix is available without ROM source/root. Global settings tested (`disable_window_blurs`) did not help this screen and was restored.

## 5. Recommendations for the ROM developer

1. **Optimize the `CustomizationPickerActivity` layout/scrolling**: avoid scaling/cropping the full-resolution wallpaper preview on every scroll frame. Options: use a fixed-size pre-scaled preview bitmap/thumbnail for the header, defer collapse animation until scroll ends, render the preview in a hardware layer, simplify the view tree (274 views / 326 kB render nodes), or disable the collapsing preview on low-end GPUs such as Exynos 5420/Mali-T628.
2. **Precompile ThemePicker and LiveWallpapersPicker in the image** (`speed` / `speed-profile`) instead of `verify/prebuilt`; this removes runtime verify/JIT work, though by itself it did not fix this screen.
3. **Investigate startup plugin initialization and post-first-frame stall**: 20 `PluginInstance$ClassLoaderFilter` warnings and 4 clock plugin loads on the main thread occur before the first frame, and about 1.1 s after `Displayed` the app creates four preview `SurfaceView`s and skips 35 frames (`Choreographer: Skipped 35 frames!`). Avoid loading all clock/plugin providers before first frame, lazy-load them, and defer or simplify creation of the preview/clock shortcut surfaces. The `WallpaperXMLParser: Couldn't find wallpaper sky` warning and `ShapeIconViewBinder: Couldn't find resource com.android.camera2` should also be checked.
4. If blur is kept on other surfaces, note the shade A/B from the new-build report (blur off helped shade: 47.3% -> 27.9% janky, p90 150 -> 81 ms), but it does not help this wallpaper scroll.

## 6. Bundle contents (relative to bundle root)

- `wallpaper_start2.txt` - cold start before AOT (2223 ms).
- `wallpaper_start_aot.txt`, `wallpaper_start_awake.txt`, `cold_start_logs.txt` - cold starts after AOT (2230-2504 ms) and logcat excerpt (Displayed +2s504ms, plugin loader warnings, wallpaper XML warning).
- `gfx_wall_first_raw.txt`, `gfx_wall_after_aot_same.txt` - mixed root-screen swipe sequence before/after AOT.
- `gfx_carousel_clean.txt` - wallpaper carousel 3 swipes after AOT, awake (1.55% janky).
- `gfx_scroll_x2100.txt` - main-page vertical scroll after AOT, awake (36.00% janky, p90 117 ms, p95 129 ms).
- `gfx_scroll_blurs_off.txt` - same scroll with `disable_window_blurs=1` (p90 150 ms; setting restored to 0).
- `gfx_more_before.txt`, `gfx_more_before2.txt` - static "Ещё обои" page swipes (page not scrollable; 0.31% / 0% janky).
- `pkg_com.android.wallpaper.txt`, `pkg_com.android.wallpaper.livepicker.txt`, `pkg_wall_after_compile.txt`, `dexopt_final.txt` - dexopt state before and after AOT compile.
- `settings_restored.txt`, `state_final.txt` - restored global settings and final device state.
- `events_wallpaper_excerpt.txt` - retained events timeline for Wallpaper & style launches/swipes.
- `w_root2.png`, `w_after_scrollx.png` - screenshots of the root screen and after vertical scroll.
- `crdroid_chagalllte_20261231_wallpaper_style_report_en.md` - this report.
- `MANIFEST.txt` - SHA-256 and sizes of bundle files.

## 7. Limitations

- adb-injected swipes only, 3 swipes per scenario, single run per configuration; no Perfetto/systrace.
- No clean pre-AOT carousel or vertical-scroll baseline (the first pre-AOT run was contaminated by the screen timeout/lock screen and is excluded). Therefore the claim "AOT did not materially improve this screen" is based on unchanged cold-start times and the small before/after mixed sequence (7.04% -> 5.97% janky).
- No root/system change was possible on the user build; deeper fixes require ROM source or a new build.
