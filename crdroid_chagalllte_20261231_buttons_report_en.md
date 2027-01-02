# Navigation-key backlight blinking with screen off - evidence and likely cause

Report date: 2026-12-31 (device clock UTC; captures 19:08-19:28 UTC).  
Device: Samsung SM-T805 `chagalllte`, build `LineageOS 24 - Revived by eightscrow (CP2A.260605.016 userdebug)`, `ro.build.type=user`, `ro.debuggable=0`, Android 17 / SDK 37.  
Kernel: `Linux 3.4.113-revived-g6b48d0ff-dirty` (`#1 SMP PREEMPT Sun Dec 13 09:34:37 UTC 2026`), source commit `6b48d0fff0149615d2aaa52d6f833a76c72c0f48` on branch `lineage-24.0`.  
This is a new standalone report; earlier reports and bundles were not modified.

## 1. Summary

User-reported symptom: the navigation-key backlight blinks while the screen is off. This report treats that as the **capacitive Back/Recents touchkeys** (driver `tc300k`, I2C `9-0060`, input device `sec_touchkey`). If the visible flashing is actually the on-screen navigation bar or the display itself, that is a different path; the evidence below only covers the physical touchkey backlight (`key_led_3.3v` / `tc300k`).

**Confirmed by on-device evidence:**

- **Android is not toggling the button light while asleep.** `dumpsys lights` was sampled 150 times from 19:14:40 to 19:15:20 while the screen was off. Every sample had the same state: `id=0` = `ff000000`, `id=2` (BUTTONS) = `ff000000`, `id=3/4/5` = `00000000`. A fresh capture at 19:28:02 while `mWakefulness=0` showed the same states (`asleep_regulators.txt`, `lights_fast_24s.txt`).
- **The `tc300k` driver never runs its suspend path on screen off on this kernel/build.** `tc300k_suspend()` would disable the IRQ, set `data->enabled = false`, call `keyled(false)` and `power(false)` (`tc300k_lineage24.c` lines 1866-1891), but it is not reachable from system suspend:
  - the driver's `dev_pm_ops` is wrapped in `#if 0` (lines 1985-1992);
  - the `.pm` assignment in `tc300k_driver.driver` is also wrapped in `#if 0` (lines 2007-2011) and contains a typo (`tc370_pm_ops`);
  - early-suspend registration is gated by `#ifdef CONFIG_HAS_EARLYSUSPEND` (lines 1795-1800 and 1947-1961), and `CONFIG_HAS_EARLYSUSPEND` is **not present** in `lineageos_chagalllte_defconfig` (which has `CONFIG_PM=y`, `CONFIG_PM_RUNTIME=y`, `CONFIG_SUSPEND=y`, `CONFIG_KEYBOARD_TC300K=y`);
  - the only remaining callers are the input device's `open`/`close` callbacks (lines 1963-1982). `dumpsys input` shows `sec_touchkey` on `9-0060/input0` with `Enabled: true`, and no `tc300k_suspend`/`tc300k_resume` messages appear in dmesg.
- **Both touchkey power rails remain enabled while the screen is off and the SoC is asleep.** Captured at 19:28:02 UTC with `mWakefulness=0` and `id=2` (BUTTONS) state `ff000000`:
  - `regulator.32` `vtouch_1.8v`: `state=enabled`, `num_users=1`, `microvolts=1900000`
  - `regulator.38` `key_led_3.3v`: `state=enabled`, `num_users=1`, `microvolts=3000000`
- **The only `tc300k ... led on/off` commands in dmesg are tied to screen on/off transitions, not to pulses during sustained screen-off.** For example, in `dmesg_1923.txt`: `led on` at 23517.11 (with `DISPLAY_ON` 23517.52), `led off` at 23526.93, `DISPLAY_ON` 23543.42, `led on` 23571.35. The fresh capture shows `led off` at 23624.88, `LCD is off` at 23656.32, `led on` at 23698.56, `DISPLAY_ON` 23698.96, `led off` at 23763.96, `LCD is off` at 23790.33. No LED command appears during the long screen-off interval that follows, and no `tc300k_suspend` message appears.

**Likely mechanism (not directly proven):** because the touchkey MCU and the `key_led_3.3v` rail stay powered while the LCD is off, the MCU/firmware remains able to drive the key LEDs even after Android has sent `TC300K_CMD_LED_OFF (0x20)` and the framework considers the light off. A firmware-side blink/pulse (for example touch, charger, or MCU internal behavior) could therefore be visible physically without any corresponding `LightsService` or `tc300k` LED command. We could not confirm the electrical waveform or MCU-internal trigger over adb; physical observation/current probe or a stop-rail test would be needed for that final link.

## 2. What was ruled out

- **Framework or notification-light pulsing:** `BUTTONS` is already `ff000000` (off) in all 150 samples across 40 s and in the fresh sleep capture; there are no LED toggles in dmesg while asleep. Settings snapshot: `notification_light_pulse=1`, but no notification LED activity is logged for this window and there is no `/sys/class/sec/led` or `/sys/class/misc/backlightnotification/notification_led` node on this build (`/sys/class/leds` contains only `leds-sec1` and `torch-sec1`).
- **Ambient/doze pulse:** `doze_enabled=0`, `doze_always_on=0`, `ambient_pulse_enabled=1` (settings snapshot); the crDroid/LineageOS setting `ambient_pulse_enabled` controls the ambient-display music visualizer, not a button LED, and doze/AOD is disabled.
- **Button-backlight timeout scheduling:** while awake, `PowerManagerService` turns the buttons light off (`BRIGHTNESS_OFF_FLOAT`) on screen off and the observed state is already off during sleep. The patch file `0008-power-Schedule-the-button-backlight-timeout-for-the-power-group.patch` fixes timeout scheduling while the device is in use; it cannot explain a light that Android has already turned off. It does not change the `tc300k` suspend path.

## 3. Device/build facts

| Property | Value |
|---|---|
| `ro.product.device` | `chagalllte` |
| `ro.build.display.id` | `LineageOS 24 - Revived by eightscrow (CP2A.260605.016 userdebug)` |
| `ro.build.type` / `ro.debuggable` | `user` / `0` |
| Android / SDK | 17 / 37 |
| Kernel | `3.4.113-revived-g6b48d0ff-dirty`, commit `6b48d0fff0149615d2aaa52d6f833a76c72c0f48` |
| `ro.boot.flash.locked` / `ro.boot.verifiedbootstate` | `1` / `green` (bootloader locked) |
| Root | Not available (`adb root` unavailable; user build) |

No settings were changed and no reboot was performed for this investigation.

## 4. Evidence details

### 4.1 Framework light state (`lights_fast_24s.txt`)

- File spans 19:14:40-19:15:20 UTC (40 s), 150 samples of `dumpsys lights`, while the screen was off after sleep at 19:08:55.
- Every sample:
  - `Light id=0 ordinal=0 color=ff000000`
  - `Light id=2 ordinal=0 color=ff000000` (BUTTONS)
  - `Light id=3/4/5 ordinal=0 color=00000000`
- Fresh check in `asleep_regulators.txt` at 19:28:02 UTC, `mWakefulness=0`: identical state; `id=2` is `ff000000`.

### 4.2 Touchkey driver path (`tc300k_lineage24.c`, `board-chagall-input.c`, `lineageos_chagalllte_defconfig.txt`)

- `tc300k_led_control()` (lines 419-468) maps a sysfs brightness value to `TC300K_CMD_LED_ON (0x10)` / `TC300K_CMD_LED_OFF (0x20)` and writes it over I2C; it logs `led on` / `led off` via `dev_notice`.
- `tc300k_suspend()` (lines 1866-1891) calls `disable_irq(data->irq)`, sets `data->enabled = false`, calls `data->pdata->keyled(false)`, `data->pdata->power(false)`, and clears `data->led_on`.
- `key_led_control()` in `board-chagall-input.c` (lines 363-390) gets/uses regulator `key_led_3.3v` and enables it for `on=true` or disables/force-disables it for `on=false`.
- `touchkey_power()` (lines 292-326) controls `vtouch_1.8v` with `regulator_enable()` / `regulator_disable()`.
- The PM callbacks are compiled out (`#if 0` at lines 1985-1992 and 2007-2011), so `tc300k_suspend()` is only called from `tc300k_input_close()` (line 1969), and `tc300k_resume()` from `tc300k_input_open()` (line 1979). With `sec_touchkey` left enabled by the input stack, screen off never invokes them.

### 4.3 Sleep-time regulator and dmesg capture (`asleep_regulators.txt`, `dmesg_1923.txt`, `dmesg_1919.txt`, `dmesg_1917.txt`)

- Capture at 19:28:02 UTC: `mWakefulness=0`, uptime `24230.98 34413.10`, lights `id=2 ff000000`, regulators:
  - `regulator.32 name=vtouch_1.8v state=enabled num_users=1 microvolts=1900000`
  - `regulator.38 name=key_led_3.3v state=enabled num_users=1 microvolts=3000000`
- Latest dmesg events from the same capture:
  - `[23624.880471] ... tc300k 9-0060: led off`
  - `[23656.318250] ... LCD is off`
  - `[23698.557961] ... tc300k 9-0060: led on`
  - `[23698.958628] ... lcd panel: DISPLAY_ON`
  - `[23763.955566] ... tc300k 9-0060: led off`
  - `[23790.331594] ... LCD is off`
  - No `tc300k_suspend` / `tc300k_resume` entries.
- Note: dmesg printk timestamps are not directly equal to `/proc/uptime` (they exclude suspend time); correlate by event order, not by raw offset.

### 4.4 Input and settings snapshots

- `dumpsys_input.txt`: device 9 `sec_touchkey`, `Path: /dev/input/event10`, `SysfsDevicePath: /sys/devices/platform/i2c-gpio.9/i2c-9/9-0060`, `Enabled: true`, `Classes: KEYBOARD`.
- `dumpsys_notification.txt`: `mNotificationPulseEnabled=true`; active notification channel `DEVELOPER_IMPORTANT` has `mLights=false`.
- `settings_secure.txt`: `doze_enabled=0`, `doze_always_on=0`, `ambient_pulse_enabled=1`, `navigation_pulse_enabled=0`, `lockscreen_pulse_enabled=0`.
- `settings_system.txt`: `notification_light_pulse=1`, `edge_light_enabled=0`.

## 5. Suggested ROM/kernel fix and verification

1. Make the `tc300k` driver participate in system suspend/resume. The minimal change is to enable the existing `tc300k_pm_ops` (remove the outer `#if 0` around the `dev_pm_ops` definition) and register it in `tc300k_driver.driver.pm` (remove the `#if 0` block and fix `tc370_pm_ops` to `tc300k_pm_ops`), or equivalently wire the existing suspend/resume callbacks through a supported PM path for this kernel. Keep the existing suspend body's ordering (disable IRQ, clear state, turn off `key_led_3.3v`, then `vtouch_1.8v`) and resume ordering (power and key LED on, then enable IRQ).
2. Ensure the input open/close callbacks and the system PM callbacks cannot double-suspend or resume a suspended device (the driver already tracks `data->enabled`; verify it under the existing `data->lock`).
3. Verify on a new build while the screen is off:
   - `dmesg` contains the `tc300k_suspend: users=...` message on sleep and `tc300k_resume` on wake;
   - `/sys/class/regulator/regulator.38/state` (`key_led_3.3v`) and regulator 32 (`vtouch_1.8v`) report `disabled` with `num_users=0`;
   - the physical Back/Recents backlight no longer blinks while asleep;
   - after wake, the capacitive keys still work and their backlight turns on with the display.
4. Optional root-only diagnostic if a test image is available: while asleep, write `0` to `/sys/class/sec/sec_touchkey/brightness` (or otherwise force `key_led_3.3v` off). If the visible blinking stops, that confirms the still-powered touchkey/LED rail as the source; this was not possible on the current user build.

## 6. Caveats

- The physical blinking itself cannot be seen through adb. The user's description is the only direct observation; the conclusion that the still-powered `tc300k`/`key_led_3.3v` domain is responsible is strongly supported by the code and state captures but the exact MCU trigger/firmware behavior was not measured.
- The current build is a locked-bootloader `user` build with `ro.debuggable=0`; no root is available. Root would require unlocking the bootloader and flashing a Magisk-patched `boot.img` from this exact ROM (data wipe and reboot); it is not needed for the kernel fix above.
