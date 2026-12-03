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

## Next round (planned 2026-11-26)

Same rules: one item at a time on its own branch, firmware + app + docs + tests, the user checks it on
the hardware, then merge. Phase A first (it makes everything after it safer), then phase B.

### Phase A — foundation

| # | Item | Plan | Needs | Status |
|---|---|---|---|---|
| 15 | **Bigger app partitions** | `partitions.csv`: two OTA slots of 0x1E0000 (1.875 MB, was 1.5 MB) using the ~800 KB unused at the end of the 4 MB flash; NVS and its offset unchanged (settings, rolls and bonds survive); `tools/bundle_firmware.sh` checks the bin against the slot size. A partition table cannot change over OTA: flashed once over USB, OTA as usual afterwards. | USB flash once | done (2026-11-26), flashed over USB; 428 KB free |
| 16 | **Camera log in the app** | Firmware keeps the last ~8 KB of log lines in a RAM ring buffer (LOG writes to UART and the buffer); BLE xfer request `log` streams it (same packets as photos); app: Camera settings → "Camera log" (view, copy). For bug reports instead of the serial port. | — | done (2026-11-26), firmware 1.7.2 |
| 17 | **Shutter calibration** | Shoot a fixed scene at manual 1/250, 1/125, 1/60 at ISO 100 (an interval run or a small `calib` helper), pull the photos from the phone, measure linearised brightness; set `EXP_LINE_US` so each step is one stop. Also check the "Last shot" readback against the set value. | the user shoots once | planned |
| 18 | **Low-battery behaviour** | With a gauge fitted: under 10 % refuse Wi-Fi / live view (`blocked`, app explains), under 5 % a warning blink on the red LED and the app card; standby sooner (idle 5 s). No effect without a gauge. | gauge for the real test | done (2026-11-26), firmware 1.7.3; untested without a gauge |

### Phase B — retro fun (mostly app)

| # | Item | Plan | Needs | Status |
|---|---|---|---|---|
| 19 | **Contact sheet** | Transfer list: "Contact sheet" per roll → one image with the frames in a grid (6 × 6 for 36), frame numbers on a film-rebate border, film name, develop date and the roll note; saved to the gallery. | — | done (2026-11-26): "Contact sheet" under each roll in the Wi-Fi transfer list |
| 20 | **Light leaks, dust & scratches** | New develop layers in FilmLook (leak strength / colour / seed, dust amount): procedural, seeded per photo so a roll varies; sliders in the photo editor and the preset editor; a few film presets get a light default. | — | done (2026-11-26): Light leak / Dust & scratches sliders (Texture); lomo, polaroid, redscale, faded, sepiasoft have a little by default |
| 21 | **Timelapse → video** | Gallery: select an interval run (or any photos) → MP4 (Android MediaCodec / MediaMuxer through MainActivity.kt, 10–30 fps, 720p) or GIF fallback; date stamp optional. | — | done (2026-11-26): Gallery → "Timelapse video": pick photos (tap, long-press for a range), 5/10/15/24 fps, H.264 MP4 1280 px into the album |
| 22 | **Burst → GIF ("boomerang")** | Firmware `burst:<n>` (4–6 frames at VGA as fast as the SD allows, one file each, names `burst_<seq>_<i>`); app: Burst chip, then auto-builds a looping GIF / MP4 (forward + back) from the frames. | — | done (2026-11-26), firmware 1.8.0: frames are ordinary digital_N at VGA (status buf/bun); the app saves burst_<first>.gif |
| 23 | **Shutter feedback on the phone** | When the status shows a new photo: haptic tick + optional shutter sound, and a small toast with the thumbnail once synced (tap → open). Switch in the Camera tab. | — | done (2026-11-26): Vibrate / Click chips, preview snackbar with Open |

| 24 | **One button** | The case has only the shutter: tap = photo (frame taken on press, saved on release, no lag); hold 2 s = flash, 4 s = next film, 6 s = pairing; a hold saves nothing. Develop, mode and Wi-Fi from the app. Film / Wi-Fi buttons off by default. Keep 5V/GND/U0T/U0R/IO0 reachable for USB recovery. | — | firmware 1.9.0 (2026-11-28), flashed over USB; to test before the header pins come off |

| 25 | **Film frames** | Retro borders (app, look/frames.dart): 35mm strip (sprocket holes, edge print, frame numbers), Instant mini / square / wide (card, date or roll note in "pen"), Light-struck edge, Darkroom print (filed carrier, paper margin), Slide mount. Photo editor: Frame chips with a preview, printed into the export. "Film frame" (Camera tab, Gallery): Off / Match the film / always one kind, printed into photos saved from the camera (auto-sync, Wi-Fi), no undo. Seeded per photo. | — | done (2026-12-01) |

| 26 | **OTA rollback** | A new firmware runs on trial: kept once a bonded phone connects (or 5 min with BLE advertising); a reset before that boots the previous one (bootloader rollback, `verifyRollbackLater` + `esp_ota_mark_app_valid_cancel_rollback`). The app says when the camera came back with its old version. | the first OTA after a USB flash to test | firmware 1.9.2 (2026-12-03) |

| 27 | **Slimmer firmware** | The old browser UI (html_main.h and its routes) is behind `FEATURE_WEB_UI` (off): the hotspot serves /rolls, /list, /photo, /update, a short page at / and the live view. ~60 KB less flash (484 KB free in the OTA slot). | an OTA + a Wi-Fi transfer to check | firmware 1.9.3 (2026-12-03) |

Order: 15 → 16 → 17 → 18 → 23 → 19 → 20 → 22 → 21 (small and safe first, the video export last).

Rules that apply to all of them:
- The BLE link must stay up in standby (no deep sleep).
- IRAM on the AI-Thinker build is nearly full: `settimeofday`, `tzset`, `gmtime_r`, `strftime` each
  broke the link. Prefer plain arithmetic + `snprintf`, and build the real board target after every change.
