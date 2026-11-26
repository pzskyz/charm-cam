# Roadmap

Features agreed on 2026-11-25, done one at a time (firmware + app + docs + tests each).
Power work is finished; its notes are in [power.md](power.md).

| # | Feature | Status |
|---|---|---|
| 1 | **Clock from the phone + capture date in EXIF.** App sends `time:<unix>,<offset>` on connect; firmware writes DateTime / DateTimeOriginal / OffsetTimeOriginal; developing on the phone keeps the date so the gallery sorts right. | done (2026-11-25) |
| 2 | **Retro date stamp** (orange 7-segment `'26 11 25` in the corner, '90s film-camera style), drawn on the phone on photos saved from the camera (auto-sync and Wi-Fi download). Switch in the Gallery tab, off by default. Photos without a capture date are left unstamped. Not yet in the photo editor (Develop tab). | done (2026-11-25) |
| 3 | **SD card space in the status**: free / total MB and the newest photo's size (`sdf`/`sdt`/`lkb`); the app shows "~N photos left" and a red card for no card / almost full (< 50 photos) / full. The shutter now refuses with no card or < 2 MB free instead of reporting ok for a photo that was never written. | done (2026-11-25) |
| 4 | **Self-timer and interval (timelapse)**: `timer:<s>` (2–60 s, red LED counts, shutter press cancels) and `interval:<s>,<n>` (5 s–1 h, n photos or until stopped); counted on the camera, standby between shots, stops on a failed photo. App: Self-timer (3 / 10 s) and Interval chips on the Camera tab, countdown / progress line with Cancel / Stop. | done (2026-11-25) |
| 5 | Viewfinder on the phone: done over Wi-Fi with item 14 instead of BLE (BLE would give ~3–5 fps). | done (2026-11-26) |
| 6 | **Firmware update from the app.** The firmware reports `fw` (FW_VERSION in config.h); `tools/bundle_firmware.sh` puts the build into the app; Camera settings offers Update when the bundled one is newer: hotspot → join → POST /update → reboot → BLE back with the new version. | done (2026-11-25) |
| 7 | **Geotag** (opt-in, off by default): photos saved within 30 min of being taken get the phone's position (GPS IFD), without re-encoding. LocationManager via MainActivity.kt (no Play services). Switch on the Camera tab; asks for the location permission. | done (2026-11-25) |
| 8 | **Analog extras** (app): a **roll note** per roll (Camera tab while shooting, Wi-Fi transfer list afterwards), written into the photos' EXIF ImageDescription when they are saved; **wait to develop** (Off / 1 h / 12 h / 1 day): a roll developed while the app watched stays "at the lab" in the transfer list until then; **double exposure** in the Develop tab: two photos on one frame (film/screen, lighten, mix), saved to the gallery. Firmware reports `rn` (rolls developed). | done (2026-11-26) |
| 9 | **Battery %**: firmware supports a MAX17048 fuel gauge on the camera's I2C bus (found by itself) or a divider on `BATTERY_ADC_PIN`; status `bat`/`bmv`; the app shows "Battery 76 % · 3.92 V" and a red card under 15 %. Wiring in [power.md](power.md). | firmware + app done (2026-11-26); needs the gauge fitted |
| 11 | **Pro mode** (digital): manual shutter (~1/2000–1/15 s) and ISO (100–3200), white balance presets, AE/AWB lock, bracketing (3 photos, −1/0/+1), JPEG quality fine / normal / basic. "Pro controls" on the Camera tab, quality in Camera settings. Shutter times come from `EXP_LINE_US` (an estimate): measure and adjust. | done (2026-11-26), verified on hardware |
| 12 | **Exposure info of each shot**: the firmware reads the actual exposure and gain back from the sensor after every photo, writes ExposureTime + ISOSpeedRatings into the EXIF (kept through develop on the phone) and reports `lex`/`liso`; the status card shows "Last shot: 1/120 s · ISO 200". | done (2026-11-26) |
| 13 | **Night mode** (digital): Night = sensor clock 5 MHz (4x slower, exposures to ~1/4 s; the idle clock, known to stream), Night+ = also the CLKRC divider doubled (8x, ~1/2 s, experimental). Longer shutter chips (1/8, 1/4, 1/2) appear in Pro controls. | done (2026-11-26), verified on hardware |
| 14 | **Live view & webcam over Wi-Fi**: MJPEG on port 81 of the hotspot (`/` page, `/stream?size=`), one viewer, photos still work while streaming. App: Live view screen (Shutter, size, rotate) and a Webcam hand-over that shows the network, password and URLs for a computer (browser, OBS virtual camera, ffmpeg + v4l2loopback). See [webcam.md](webcam.md). USB webcam / mass storage needs an ESP32-S3 board. | done (2026-11-26) |
| 10 | **Find my camera**: `find` → 8 s of short double flash pulses + red blink; flashlight button in the app bar. | done (2026-11-25) |

Rules that apply to all of them:
- The BLE link must stay up in standby (no deep sleep).
- IRAM on the AI-Thinker build is nearly full: `settimeofday`, `tzset`, `gmtime_r`, `strftime` each
  broke the link. Prefer plain arithmetic + `snprintf`, and build the real board target after every change.
