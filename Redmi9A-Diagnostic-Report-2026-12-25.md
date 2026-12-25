# Diagnostic Report — Redmi 9A (`blossom` / `dandelion`)

- **Date:** 2026-12-25 (host) / 2026-12-24 19:39 device time
- **Device serial:** `SOPJYDWW7XFYQK89`
- **Build:** `CQ2A.261111.001-CP2A.260605.016 dev-keys` (`aospa_blossom`, AOSPA 17.1.1 Unofficial, Android 17)
- **Access:** ADB shell only (`uid=2000(shell)`, no root, no `su`)
- **Scope:** ADB health check, critical system errors, and live-wallpaper / GIF diagnosis

---

## 1. Executive Summary

| # | Finding | Severity | Status |
|---|---------|----------|--------|
| 1 | `vtservice` crash-loops every ~5 s due to missing `AudioTrack` symbol in `libsink-mtk.so` | **Critical** | Present since boot; ROM/vendor-side fix only |
| 2 | GIF live wallpapers don't work because `VideoWallpaperService` only renders video via `MediaPlayer` | Functional limitation | ROM code limitation; MP4 or third-party app workaround |
| 3 | Pixel live wallpapers hidden (`android:enabled="false"`) and cannot be enabled from shell | Feature limitation | Needs root / ROM repack |
| 4 | Pixel 10 Emoji video wallpapers crash because `/product/wallpaper/{video,image}` assets are missing | Feature limitation | Missing ROM assets; not restorable via shell |
| 5 | Memory pressure on 2 GB device (free RAM ~25–35 MB, zram active, load ~9.6) | Moderate | Expected for Android 17 on 2 GB; monitor |
| — | App crashes, ANRs, watchdogs, `system_server` restarts, tombstones | None found | Clean in logcat buffers and DropBox |

No permanent device changes were made during diagnosis.

---

## 2. ADB / Device Status

Checked at 2026-12-24 19:39 device time:

- `adb devices -l`: `SOPJYDWW7XFYQK89  device  product:aospa_blossom  model:M2006C3LI  device:dandelion  transport_id:15`
- Device state: booted to Android (`adb get-state` = `device`); earlier it was briefly in TWRP recovery (`twrp_blossom`), then booted normally.
- `sys.boot_completed = 1`, battery level 100%, status charging.
- `uptime`: 15 min, load average 9.61 / 9.67 / 6.76.
- `adb shell` functional as `uid=2000(shell)`, SELinux context `u:r:shell:s0`; no root.

---

## 3. Critical Error: `vtservice` Crash Loop

### Symptom

`/system_ext/bin/vtservice` fails to link and dies immediately on every launch, roughly every 5 seconds:

```
F linker: CANNOT LINK EXECUTABLE "/system_ext/bin/vtservice":
cannot locate symbol "_ZN7android10AudioTrackC1E19audio_stream_type_tj14audio_format_t20audio_channel_mask_tj20audio_output_flags_tRKNS_2wpINS0_19IAudioTrackCallbackEEEi15audio_session_tNS0_13transfer_typeEPK20audio_offload_info_tRKNS_7content22AttributionSourceStateEPK18audio_attributes_tbfi"
referenced by "/system_ext/lib/libsink-mtk.so"...
```

### Evidence

- `getprop init.svc.vtservice` → `restarting`
- `getprop sys.init.updatable_crashing_process_name` → `vtservice`
- `logcat -d -b crash | grep -c vtservice` → **166 occurrences** within 15 minutes of boot (first at 19:25:33, continuing through 19:39).
- `vtservice_hidl` (pid 995) is running normally, but the on-demand `vtservice` binary can never start.
- `com.mediatek.ims` (pid 3656) polls for the missing `media.VTS` service every 5 seconds indefinitely:
  `Service media.VTS didn't start. Returning NULL` / `Waiting for service 'media.VTS'`.
- Each crash triggers `flags_health_check`: `ServerConfigurableFlagsReset ... updatable crashing detected, resetting flags` and a denied property write warning (`persist.device_config.activity_manager.use_compaction`).

### Cause

ABI mismatch: the prebuilt MediaTek library `/system_ext/lib/libsink-mtk.so` references an `android::AudioTrack` constructor signature that does not exist in the Android 17 `libmedia` loaded on this build. This is a ROM/vendor binary incompatibility, not a corrupt file or data issue.

### Impact

- MTK/IMS video telephony (`vtservice`, `media.VTS`) is broken (ViLTE / video calling).
- Constant process restarts, binder polling, log spam, and repeated config-flag resets cause unnecessary CPU wakeups and battery drain.
- Does **not** crash the UI, `system_server`, or normal apps; regular audio/video apps are unaffected.

### Recommended Fix

ROM/vendor side only (not possible through ADB shell):

1. Rebuild `vtservice` and `libsink-mtk.so` against the Android 17 `libmedia` / `AudioTrack` ABI, or
2. Update the vendor blobs for this build, or
3. Remove/disable the `vtservice` init service from the vendor image until fixed.

Until then, expect the log spam and some battery/CPU overhead from the restart loop.

---

## 4. Memory / Load Observation

At 19:39 device time:

- `MemTotal`: 1,850,868 kB (~1.85 GB)
- `MemFree`: ~32 MB; `MemAvailable`: ~347 MB
- zram: ~267 MB used of ~1.11 GB (observed earlier in the same boot)
- `kswapd0` active; load average ~9.6 on a 4-core MT6833-class SoC (boot was ~15 minutes prior)

Not a crash or failure, and normal-ish for Android 17 on a 2 GB device, but the device is under persistent memory pressure. This can make heavy animations (e.g., a 50-frame 800×1412 GIF wallpaper) noticeably laggy.

---

## 5. Live Wallpaper / GIF Diagnosis

### Built-in `VideoWallpaperService`

- Component: `com.android.settings.themes.VideoWallpaperService` (inside `com.android.settings`, `/system_ext/priv-app/Settings/Settings.apk`, `classes3.dex`).
- `MediaUtils` allows extensions `mp4`, `gif`, `webp` in the picker.
- On selection, the file is copied byte-for-byte to `/sdcard/ASCP/Wallpapers/processed/wallpaper_<timestamp><ext>` and then copied unchanged to `/sdcard/ASCP/Wallpapers/active_wallpaper.mp4` with no transcoding.
- `VideoWallpaperService$VideoEngine.createMediaPlayer` only uses `android.media.MediaPlayer`. There is **no** `ImageDecoder`, `AnimatedImageDrawable`, `Movie`, or any GIF decoder in the service.

### Test GIF

- File: `/sdcard/ASCP/Wallpapers/processed/wallpaper_20261224_164206.gif`
- Valid `GIF89a`, 11,628,366 bytes, 800×1412, 50 frames, looped (`NETSCAPE2.0`), under the 50 MB limit.
- Logcat:
  - `E/MediaUtils: Failed to extract thumbnail from .../wallpaper_20261224_164206.gif`
  - `RuntimeException: setDataSource failed: status = 0x80000000` at `MediaMetadataRetriever.setDataSource`
- Because the GIF is renamed to `active_wallpaper.mp4` without conversion, `MediaPlayer` cannot play it; the wallpaper falls back to static `ImageWallpaper`, which shows only the first frame.
- Conclusion: GIF failure is a ROM code limitation, not a corrupt file.

### Test MP4 (working control)

- `/sdcard/ASCP/Wallpapers/processed/wallpaper_20261224_164423.mp4`
- 788,493 bytes, H.264 (`avc1`), `mp42` container — valid and playable by the built-in service.

### Pixel Live Wallpapers

- `com.google.pixel.livewallpaper` (PixelLiveWallpaperPrebuilt) has 41 wallpaper services, all declared `android:enabled="false"`; none appear in the wallpaper picker.
- `adb shell pm enable` fails: `SecurityException: Shell cannot change component state ... to 1`. Requires root or ROM repack with manifest/overlay change.

### Emoji Video Wallpapers

- `com.google.android.apps.emojiwallpaper` garden entries (`:green`, `:sterling`) crash/SIGKILL because required media under `/product/wallpaper/{video,image}` is absent from the ROM.
- Built-in Emoji, Wonderland, ThemePicker, and Settings video wallpaper services remain enabled.
- `/product` is read-only and the assets are missing; not restorable via shell.

### Source / Build Guidance for GIF Support

- Official AOSPA Settings repo: `https://github.com/AOSPA/android_packages_apps_Settings` (branch `calcite`). Verified: this public tree does **not** contain `VideoWallpaperService`, `VideoWallpaperSection`, `MediaUtils`, or a `com/android/settings/themes` package — the video-wallpaper feature on this build is a custom addition (the APK also contains related custom classes such as `LockGlympsSettings` and `SystemUtils`).
- Therefore the exact source for the installed feature was not located in the public AOSPA Settings repo. The build identifies itself as `aospa_blossom` (unofficial), so the source likely lives in the maintainer's local patches/device tree rather than upstream AOSPA.
- To add GIF rendering in a ROM build: modify the Settings app's `VideoWallpaperService` (or the corresponding custom source) to detect GIF/WebP animation and draw frames via `ImageDecoder` + `AnimatedImageDrawable` onto the wallpaper `Surface`, or transcode/animate with a GIF decoder library, then rebuild and replace Settings in the ROM.
- Ready-made open-source alternatives (sideload APK; device has no Play Store/GMS):
  - `net.redwarp.gifwallpaper` — GIF Live Wallpaper (F-Droid)
  - `io.github.codeg0blin.videowallpaper` — Video Live Wallpaper v1.3.0+ with GIF support (F-Droid)
  - `com.graytsar.livewallpaper` — Rei (Play Store)
- Caveat: the 11.6 MB / 50-frame 800×1412 GIF may be heavy on the 2 GB Redmi 9A. Converting the GIF to H.264 MP4 remains the smoothest workaround for the built-in service.

---

## 6. Other Log Observations (Non-Critical)

- `flags_health_check` resetting config flags on every `vtservice` crash (consequence of finding #1).
- `Unable to set property "persist.device_config.activity_manager.use_compaction": PROP_ERROR_PERMISSION_DENIED` — follows the flag resets, benign.
- `WifiService: Attempt to retrieve Passpoint configuration with null osuProviders` — benign warning.
- `bq2560x` charger/battery log lines — normal charging driver activity.
- No DropBox crash/ANR entries; only `storage_trim`, `SYSTEM_BOOT`, `SYSTEM_LAST_KMSG`, `SYSTEM_AUDIT` at boot.
- No FATAL EXCEPTION from apps, no `system_server` watchdog, no tombstones, no OOM-kill messages.

---

## 7. Recommended Next Steps

1. **ROM-side:** fix the `vtservice` / `libsink-mtk.so` `AudioTrack` ABI mismatch, or disable the `vtservice` init service to stop the 5-second crash loop and IMS polling.
2. **For GIF wallpapers now:** convert the GIF to H.264 MP4 and apply through the built-in video wallpaper picker.
3. **For GIF wallpapers natively:** sideload a GIF-capable live wallpaper app (e.g., GIF Live Wallpaper or Video Live Wallpaper v1.3.0+) or patch Settings' `VideoWallpaperService` to render GIFs with `AnimatedImageDrawable`.
4. **Optional:** re-check device memory/load after the crash loop is fixed; investigate whether the unofficial `aospa_blossom` maintainer's source tree is available if a ROM patch is desired.
