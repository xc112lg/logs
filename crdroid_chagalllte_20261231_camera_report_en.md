# Camera not working on the 2026-12-30 build - root cause from on-device logs

Report date: 2026-12-31 (device clock UTC).
Device: Samsung SM-T805 `chagalllte`, build `LineageOS 24 - Revived by eightscrow (CP2A.260605.016 userdebug)`, `ro.build.type=user`, `ro.debuggable=0`, Android 17 / SDK 37, 32-bit `zygote32`.
This is a new standalone report; earlier reports and bundles were not modified.

## 1. Summary (confirmed)

- Camera cannot open. Aperture (`org.lineageos.aperture`, versionName 17) launches normally (`COLD`, `TotalTime 1390 ms`) and shows a black viewfinder with the message "Ошибка при настройке сессии. Приложение попытается восстановиться." ("Error setting up session. The app will try to recover.") - see `cam_repro2.png`.
- Root cause is in the vendor camera HAL / linker namespace, not in the app or permissions:
  - The legacy Exynos camera HAL shim `/vendor/lib/hw/camera.exynos5.so` (log tag `ChagallCameraHAL`) runs `dlopen("/vendor/lib/libexynoscamera.so")`.
  - `libexynoscamera.so` (the stock Exynos camera blob) has `DT_NEEDED: libcamera_client.so`.
  - The camera provider runs in linker namespace `default`; `/linkerconfig/ld.config.txt` contains **0** occurrences of `libcamera_client`, and there is no `/vendor/lib/libcamera_client.so` (only the platform-private `/system/lib/libcamera_client.so` exists).
  - Therefore every open fails at the loader:
    `E ChagallCameraHAL: dlopen(/vendor/lib/libexynoscamera.so) failed: dlopen failed: library "libcamera_client.so" not found: needed by /system/vendor/lib/libexynoscamera.so in namespace (default)`
  - Consequence chain: `CamDev-impl: open: cannot open camera 0!` -> `CameraProviderManager: openAidlSession: Transaction error opening a session for camera device 0` -> `Camera3-Device: Camera 0: initialize: Could not open camera session: Function not implemented (-38)` -> `CameraService: connectHelper: Could not initialize client from HAL.`
- This is not a permission or app issue: Aperture has `android.permission.CAMERA: granted=true` (GRANTED_BY_DEFAULT), the camera service enumerates 2 camera devices, and `cameraserver` rejects the open at the HAL session level. Any camera app using the same HAL would fail the same way.

## 2. Reproduction and measurements

Controlled run (screen awake/unlocked; logcat cleared; Aperture force-stopped, then launched):

- `am start -W -S -n org.lineageos.aperture/.CameraLauncher` -> `Status: ok`, `LaunchState: COLD`, `TotalTime: 1390 ms`, `WaitTime: 1397 ms`. Focus: `org.lineageos.aperture/org.lineageos.aperture.CameraLauncher`.
- In this single run, `ChagallCameraHAL` `dlopen` failed **21 times** between 13:42:02.549 and 13:42:13.591 (about every 0.5 s while the app retried).
- `dumpsys media.camera` after the run retains **50** `REJECT device 0 client for package org.lineageos.aperture` entries (43 for the controlled run PID 26822, 7 for the earlier 13:41:53-54 attempt PID 26522), each with `Failed to initialize camera "0": Function not implemented (-38)`. Active camera clients: none; both devices remain closed.
- App side logs confirm the HAL error propagation: `CXCP: CameraId-0: onError CameraError(ERROR_CAMERA_DEVICE)` and `Failed to retrieve active camera for CameraId-0. Last camera error was CameraError(ERROR_CAMERA_DEVICE)`.
- The identical error already existed before the controlled run: `logcat_before_1339_excerpt.txt` shows the same `ChagallCameraHAL`/`CamDev-impl`/`Camera3-Device` chain at 13:39:49. The first `dumpsys media.camera` capture in this session (13:39) also showed earlier Aperture PID 22694 rejects at 13:28:11-21 with the same reason; those older service-event entries were later rotated out of the 50-entry log and are not in the final `media_camera.txt`.

First failure block (13:42:02.549-02.550, provider PID 3397, cameraserver PID 3486):

```
E ChagallCameraHAL: dlopen(/vendor/lib/libexynoscamera.so) failed: dlopen failed: library "libcamera_client.so" not found: needed by /system/vendor/lib/libexynoscamera.so in namespace (default)
E CamDev-impl: open: cannot open camera 0!
E CameraProviderManager: openAidlSession: Transaction error opening a session for camera device 0:
E Camera3-Device: Camera 0: initialize: Could not open camera session: Function not implemented (-38)
E Camera2ClientBase: initializeImpl: Camera 0: unable to initialize device: Function not implemented (-38)
E CameraService: connectHelper: Could not initialize client from HAL.
```

## 3. Binary and linker evidence

All libraries below are ELF32 (ARM), matching the 32-bit build.

- `/vendor/bin/hw/android.hardware.camera.provider-service_32.samsung` (AIDL provider, 128,220 bytes) is started by `/vendor/etc/init/android.hardware.camera.provider-service_32.samsung.rc` as user `cameraserver`, group `camera`. It links `camera.device-impl.samsung.so`, `libcamera_metadata.so`, `libhardware.so` and standard libs.
- `/vendor/lib/hw/camera.exynos5.so` (84,676 bytes, SONAME `camera.exynos5.so`):
  - `DT_NEEDED` includes `libchagall_camera_compat.so`, `libhardware.so`, `libion_exynos.so`, `libcamera_metadata.so` (no `libcamera_client.so`).
  - Contains the strings `ChagallCameraHAL`, `dlopen(%s) failed: %s`, `/vendor/lib/libexynoscamera.so`, and `ChagallCameraHAL cam%d: ...`.
  - It is the only camera HAL module matching `/vendor/lib/hw/camera*`.
- `/vendor/lib/libexynoscamera.so` (411,840 bytes, SONAME `libexynoscamera.so`):
  - `DT_NEEDED`: `libutils.so, libcutils.so, libbinder.so, liblog.so, libcamera_client.so, libhardware.so, libvdis.so, libexynosutils.so, libhwjpeg.so, libexynosv4l2.so, libexynosgscaler.so, libion.so, libcsc.so, libsecnativefeature.so, libexpat.so, libpower.so, libc++.so, libdl.so, libc.so, libm.so`.
  - Imports 344 undefined dynamic symbols; 147 of them are `android::CameraParameters` (144) and `android::DurationTimer` (3) symbols normally provided by `libcamera_client.so`.
- `/vendor/lib/libchagall_camera_compat.so` (32,792 bytes, SONAME `libchagall_camera_compat.so`):
  - `DT_NEEDED`: only `libutils.so, liblog.so, libc++.so, libc.so, libm.so, libdl.so`.
  - Defines 190 dynamic symbols, including all 144 `android::CameraParameters` and 3 `android::DurationTimer` symbols imported by `libexynoscamera.so` (147/147 covered, 0 missing; `compat_symbol_coverage.txt`).
  - This strongly suggests the ROM already ships a compat shim intended to replace the platform `libcamera_client` for the old Exynos blob, but the blob still declares `DT_NEEDED: libcamera_client.so` and the dynamic loader fails before any symbol resolution can use the shim.
- Filesystem check (`camera_libs.txt`):
  - `/system/lib/libcamera_client.so` exists (458,116 bytes).
  - `/vendor/lib/libcamera_client.so` is **missing**.
  - `/system/lib/libcamera2ndk.so` exists (238,808 bytes), but nothing in `libexynoscamera.so` references it.
- Linker config (`ld_config_default_namespace.txt`, `ld_config_facts.txt`):
  - `/linkerconfig/ld.config.txt` has `namespace.default.search.paths` containing `/system/lib` and `/system/system_ext/lib`, and `namespace.default.link.system.shared_libs` includes `libcamera_metadata.so` but **not** `libcamera_client.so`.
  - `libcamera_client` appears 0 times in the whole `ld.config.txt`; the provider binary is under `/vendor/bin/` (vendor default namespace) and the log explicitly reports namespace `(default)`.
  - Therefore both the search-by-soname and the namespace link whitelist prevent loading `libcamera_client.so` from `/system/lib` even though the file exists and is world-readable.

## 4. Assessment and caveats

- The failure happens before the app receives a camera device: the provider cannot load its legacy HAL blob because of the missing `libcamera_client.so` dependency in the vendor linker namespace.
- No root is available on this user build, so the linker namespace/library set cannot be changed on-device. This requires a ROM-side fix and a new build.
- Camera 1 (front) was not separately tested: Aperture opens camera 0 first and retries it; `media.camera` event log only shows camera 0 rejections. Since `/vendor/lib/hw/camera.exynos5.so` is the only camera HAL module and `libexynoscamera.so` is loaded for the Exynos HAL, camera 1 is very likely affected by the same loader failure, but that is not verified.
- Once `libcamera_client.so` resolves, other missing dependencies or symbols in the old Exynos HAL stack (e.g. `libvdis.so`, `libexynosutils.so`, `libhwjpeg.so`, `libexynosv4l2.so`, `libexynosgscaler.so`, `libion.so`, `libcsc.so`, `libsecnativefeature.so`) may surface; this cannot be known until the fix is applied and the HAL actually opens. The log currently stops at the first unresolved library.
- No system, vendor, data or app settings were modified during this investigation; Aperture was force-stopped and the device returned to the home screen. No reboot was performed.

## 5. Recommendations for the ROM developer

1. **Satisfy `libcamera_client.so` in the vendor namespace using the existing compat shim** (preferred, smallest change):
   - Build `libchagall_camera_compat.so` with SONAME `libcamera_client.so` and install it as `/vendor/lib/libcamera_client.so`, keeping a compatibility name/symlink for the existing `DT_NEEDED: libchagall_camera_compat.so` in `camera.exynos5.so` (or add a tiny vendor library named `libcamera_client.so` that re-exports the 147 `CameraParameters`/`DurationTimer` symbols). Ensure the linker loads a single instance (same SONAME) to avoid duplicate C++ objects.
   - The shipped `libchagall_camera_compat.so` already covers all 147 `CameraParameters`/`DurationTimer` symbols imported by `libexynoscamera.so`, so no new ABI work should be needed for those symbols.
2. **Alternative:** patch `/vendor/lib/libexynoscamera.so` `DT_NEEDED` from `libcamera_client.so` to `libchagall_camera_compat.so` (if modifying the blob is acceptable), or rebuild the blob against the shim.
3. **Not recommended:** exposing the platform `/system/lib/libcamera_client.so` to the vendor namespace. It is a private platform library and may be ABI-incompatible with the old blob; the ROM's own compat shim is the intended replacement.
4. **Verification after fix:** launch Aperture with `logcat` cleared; confirm there is no `ChagallCameraHAL: dlopen(...) failed` line, `dumpsys media.camera` shows a connected client / active session, and take test photos/videos with rear and front cameras. Check whether the next failure (if any) is another missing dependency or symbol from the list in section 3.

## 6. Bundle contents

- `crdroid_chagalllte_20261231_camera_report_en.md` - this report.
- `logcat_camera_failure_excerpt.txt` - launch lines, first 3 HAL open-failure chains, app-level error and failure summary (21 `dlopen` failures, 13:42:02.549-13:42:13.591).
- `logcat_repro2.txt` - full captured main+system logcat of the controlled reproduction (logcat was cleared immediately before the launch).
- `logcat_before_1339_excerpt.txt` - identical HAL failure chain from the pre-reproduction logcat at 13:39:49.
- `media_camera.txt` - `dumpsys media.camera` after the reproduction: camera service event log (50 REJECTs: 43 for PID 26822, 7 for PID 26522), device info and provider/HAL static info.
- `cam_repro2.png` - screenshot of Aperture: black viewfinder with the session error message.
- `ui_cam_repro2.xml` - UI dump from the same run.
- `repro_launch_window_key.txt` - `am start -W` result and focused window info.
- `camera_libs.txt` - existence/size of camera libraries and `grep -rl` results for `libcamera_client`, `libexynoscamera`, `ChagallCameraHAL`.
- `elf_analysis.txt` - SONAME and DT_NEEDED for `libexynoscamera.so`, `camera.exynos5.so`, `libchagall_camera_compat.so`, `camera.device-impl.samsung.so`, provider binary.
- `compat_symbol_coverage.txt` - proof that `libchagall_camera_compat.so` covers all 147 CameraParameters/DurationTimer symbols imported by `libexynoscamera.so`.
- `ld_config_default_namespace.txt` - relevant `/linkerconfig/ld.config.txt` namespace entries; `ld_config_facts.txt` - summary counts including 0 occurrences of `libcamera_client`.
- `camera-provider.rc`, `camera-provider-manifest.xml` - provider service definition and VINTF manifest.
- `aperture_package_key.txt` - Aperture version, code path, CAMERA permission granted, dexopt state.
- `basic.txt` - device date/uptime/build facts.
- `MANIFEST.txt` - sizes and SHA-256 of every file in this bundle.
