# Charm-Cam BLE protocol (v3)

The camera exposes one GATT service. The phone app uses it to read status,
change film / mode / flash, edit the film presets, trigger the shutter and ask
the camera to start its Wi-Fi hotspot. Photos can be fetched over BLE one by one (see
[Photo transfer](#photo-transfer-xfer)), which is how the app saves every new shot right away;
the Wi-Fi hotspot is for bulk transfers (whole rolls).

Implementation: `esp32cam_camera-v1.2/ble.ino` (NimBLE). Enable with `FEATURE_BLE` in `config.h`.

- Device name: `Charm-Cam` (`BLE_DEVICE_NAME`), advertising the service UUID below.
- Service UUID: `7f1d0001-6e3c-4a5b-9a64-0c8a1f3d2e10`

| Characteristic | UUID | Properties | Content |
|---|---|---|---|
| Status | `7f1d0002-…` | read, notify | JSON, see below |
| Command | `7f1d0003-…` | write | UTF-8 text command |
| Films | `7f1d0004-…` | read | `natural,kodak,ilford,...` (film ids in table order) |
| Presets | `7f1d0005-…` | read, write | 4 × int8 per film, same order as Films |
| Wi-Fi | `7f1d0006-…` | read | `{"ssid":"…","pass":"…"}` or `{}` |
| Xfer | `7f1d0007-…` | write, notify | request in, file / list stream out |

(`…` = `-6e3c-4a5b-9a64-0c8a1f3d2e10`.)

## Pairing and security

All characteristics require an **encrypted link**; a connection is only trusted
(its writes are executed, Wi-Fi credentials are published) once it is encrypted
**and bonded**. Pairing is "just works" (the camera has no display or keypad), so
the protection against strangers is the **pairing window**:

1. Hold the shutter button for **6 s**. The red LED ticks once at 2 s (release there
   = flash on / off) and twice at 4 s (release there = next film); at 6 s it blinks
   5 times fast = window open. No photo is saved for a hold
   (`BLE_PAIR_WINDOW_MS`, 60 s). Status `"pair":true` while open.
2. The phone connects and bonds (Android: first read of any characteristic
   triggers the pairing dialog; iOS likewise). On success the flash LED blinks
   twice and the window closes (one bond per window).
3. Later connections of a bonded phone need no button press.

A bond created while the window is closed is deleted again and the peer is
disconnected. Bonds persist in NVS (NimBLE keeps a few; the oldest is evicted).
`pair:clear` removes all bonds.

## Status (JSON)

```json
{"v":2,"film":"kodak","mode":"analog","fr":12,"tot":36,"dev":false,
 "flash":true,"wifi":false,"pair":false,"bonds":1,"res":"ok"}
```

| Field | Meaning |
|---|---|
| `v` | protocol version |
| `film` | loaded film id (digital mode: the look picked with `film:<id>`, default `natural`; analog with no roll: empty) |
| `mode` | `analog` or `digital` |
| `flat` | Flat mode on/off |
| `pw` | power state: 0 awake, 1 awake with the sensor still off (it starts with the next shot), 2 standby (sensor off, CPU slowed, SD unmounted, slow BLE link; still connected) |
| `fw` | firmware version (`FW_VERSION` in config.h); absent on older firmware |
| `ex` | pro mode shutter time in µs, 0 = auto exposure (absent: firmware without pro mode) |
| `iso` | pro mode ISO 100..3200, 0 = auto gain |
| `wb` | pro mode white balance, -1 = the film preset's, 0..4 auto / sunny / cloudy / office / home |
| `lck` | AE/AWB lock: 0 off, 1 waiting for the exposure to settle, 2 locked |
| `bkt` | bracketing 0 / 1 |
| `q` | JPEG quality 0 fine, 1 normal, 2 basic |
| `bat` / `bmv` | battery % and mV (battery.ino); `bat` -1 = no fuel gauge / divider fitted. Under 10 % `wifi:1` answers `blocked` (no hotspot); under 5 % the red LED blinks twice every 30 s and standby comes after 5 s at most |
| `rn` | rolls developed so far: the roll being shot becomes `r<rn+1>_<film>` when developed (the app keys roll notes and the lab wait on it) |
| `buf` / `bun` | the last burst: number of its first digital photo and how many (0 = none yet) |
| `nt` | night mode 0 off, 1 Night, 2 Night+ |
| `lv` | live view running (stream.ino, port 81 on the hotspot): frames per second × 10, 0 = nobody watching. See [webcam.md](webcam.md) |
| `lex` / `liso` | what the sensor used for the newest photo: exposure in µs (read back from the AEC registers, converted with `EXP_LINE_US`, approximate) and ISO (gain × 100). Also written into the photo's EXIF (ExposureTime, ISOSpeedRatings). 0 = not known yet |
| `sdf`, `sdt` | SD card free / total MB; -1 = no card. The shutter refuses (`fail`, 3 red blinks) with no card or under 2 MB free |
| `lkb` | size of the newest photo in KB (0 = none yet this boot); the app estimates photos left from it |
| `ids` | standby after this many idle seconds, 0 = never (absent on older firmware) |
| `sz`, `szm` | photo size now / largest this board can hold (`qvga`, `vga`, `svga`, `xga`, `sxga`, `uxga`); a board without PSRAM stops at `svga` |
| `ds` | number of the newest digital photo (`digital_<ds>.jpg`); changes with every digital shot |
| `fr`, `tot` | frames taken / roll size (digital: photo count / 0) |
| `dev` | current analog roll already developed |
| `flash`, `wifi`, `pair` | flash enabled, hotspot running, pairing window open |
| `bonds` | number of stored bonds |
| `res` | result of the last command: `ok`, `blocked`, `bad`, `fail` |

The camera notifies whenever the JSON changes. **Request MTU 247 or more**: the
full JSON (~130 bytes) is only notified if it fits in one packet; with a small
MTU the camera sends the hint `{"u":1}` instead and the app should read the
characteristic. Always read Status once after connecting.

## Commands (write to Command, UTF-8, ≤ 40 bytes)

| Command | Effect |
|---|---|
| `cap` | take a photo (same rules as the shutter button) |
| `exp:<us>` | pro mode (digital only; analog keeps everything automatic): manual shutter, 50..1000000 µs, `exp:0` = auto. Converted to sensor lines with `EXP_LINE_US` (approximate); the OV2640 tops out near 1/15 s. Persisted. Clears the lock |
| `iso:<n>` | manual gain, ISO 100..3200 (1x..31x), `iso:0` = auto. Persisted. Clears the lock |
| `wb:film` / `wb:<0..4>` | white balance from the film preset, or a fixed preset. Persisted. Clears the lock |
| `lock:1` / `lock:0` | AE/AWB lock (digital only, else `blocked`): wakes the sensor, waits `PRO_LOCK_SETTLE_MS` for the auto exposure to settle, then stops AEC/AGC/AWB where they are (`lck` 1 → 2). Not persisted; leaving digital mode drops it |
| `bkt:1` / `bkt:0` | bracketing (digital only): every shot (button, `cap`, timer, interval) makes 3 photos: normal, −1, +1 (manual shutter: half / double time; auto: AE level −2 / +2). Not while an auto exposure is locked. Persisted |
| `burst:<2..8>` | digital only (else `blocked`; also while the live view runs): that many photos in a row as fast as the card allows, at VGA (or the photo size if smaller), as ordinary `digital_N` files; then `buf`/`bun` point at them. The app makes a looping GIF |
| `night:<0..2>` | night mode (digital only, else `blocked`; analog always runs at the normal clock): 1 = sensor clock `NIGHT_XCLK_MHZ` (5 MHz, 4x slower, the idle clock known to keep streaming): auto exposure goes up to ~1/4 s; 2 = also the sensor's CLKRC divider doubled (8x, ~1/2 s, experimental; re-applied after every frame size change). Manual shutter times and the reported `lex` follow the slower lines. Live view and each shot slow down the same way. Persisted. Clears the lock |
| `q:<0..2>` | JPEG quality fine / normal / basic (sensor quality 6 / 10 / 16; boards without PSRAM start at 10). Applied at once. Persisted |
| `find` / `find:0` | find the camera: 8 s of short double flash pulses and a fast red blink; `find:0` stops early |
| `wake` | leave standby / sensor-off now (any command also leaves standby) |
| `timer:<s>` | self-timer: one photo after s seconds (2..60); `timer:0` cancels. The red LED blinks each second, fast for the last 2 s; a shutter press during the count cancels it. `blocked` when no photo could be taken (analog: no film / roll full). Status `tmr` = seconds left |
| `interval:<s>,<n>` / `interval:0` | interval shooting: one photo every s seconds (5..3600), n photos (0..9999, 0 = until stopped), the first one s seconds after the command; `interval:0` stops. The camera counts by itself (the phone may sleep or leave) and goes to standby between photos as usual. Stops by itself when a photo fails (roll full, SD full, no card). Status `iv` (0 = off), `ivc` taken, `ivn` planned |
| `time:<unix>,<offset>` | wall clock from the phone: Unix seconds and the UTC offset in minutes (`time:1764079389,420`). The app sends it on every connect. Photos taken after it carry `DateTime`, `DateTimeOriginal` and `OffsetTimeOriginal` in their EXIF; after a reset the camera has no clock until the next connect. `bad` for junk, a time before 2023 or an offset beyond ±14 h |
| `dev` | develop the roll and load a fresh roll of the same film |
| `flat:1` / `flat:0` | Flat mode: the sensor sends a soft neutral image (contrast -1, saturation -1, no effect, auto WB, default gain) whatever the film; the phone applies the look. Persisted. Status `"flat"` |
| `idle:<s>` | standby after this many idle seconds, 0 = never (0..3600, digits only, else `bad`). Standby: the OV2640 is powered down, the CPU runs at 80 MHz, the SD card is unmounted (boards with PSRAM) and the camera asks the phone for a slow connection (100–200 ms interval, latency 4). The link stays up: any command, a new connection or a button wakes the camera at once (fast connection asked for again, card mounted again); the sensor starts with the next shot (~0.4 s, drops 5 frames). There is no deep sleep (it would drop the link; use the power switch). Nothing goes idle while Wi-Fi is on, a transfer runs or the pairing window is open. Persisted. Status `ids` |
| `size:<id>` | photo size (`qvga` 320x240 … `uxga` 1600x1200); the board saves it and restarts (about 8 s; reconnect) so the camera starts with the whole heap; `bad` above `szm`. Persisted |
| `film:<id>` / `film:next` | analog: load a new roll, `blocked` while a roll is in progress; digital: pick the look for the next photos (saved) |
| `mode:analog` / `mode:digital` | switch mode |
| `flash:1` / `flash:0` | flash on / off |
| `wifi:1` | start the hotspot with a **one-time random password**, then read the Wi-Fi characteristic |
| `wifi:0` | stop the hotspot |
| `presets:reset` | restore the factory film presets |
| `pair:clear` | delete all bonds and disconnect clients |

The outcome is reported in the `res` field of the next Status update. Commands
run on the camera's main loop, so a command that blocks (e.g. `cap`, ~0.5 s) delays
the next one.

## Presets (read / write)

`FILM_COUNT × 8` bytes (24 films = 192 B), one signed byte each, film order as in the Films
characteristic: `brightness, saturation, contrast, effect, wb, ae, gain, reserved`.
(Protocol v1 had 4 bytes per film; Status `"v"` is 2 now. Derive the film count from
the Films characteristic and the stride from `length / count`.)

- brightness / saturation / contrast: −2 … 2
- effect: 0 none, 1 negative, 2 grayscale, 3 red, 4 green, 5 blue, 6 sepia
  (the colour effects are monochrome tints)
- wb: white balance 0 auto, 1 sunny, 2 cloudy (warm), 3 office, 4 home (cool)
- ae: exposure compensation −2 … 2
- gain: AGC gain ceiling 0 … 6 (2x … 128x), −1 = sensor default
- reserved: 0

Write the whole table in one write (needs MTU ≥ 195 or a long write; invalid values or a
wrong length → `bad`, nothing is changed). Valid tables are stored in NVS and applied
immediately. A table stored by an older firmware layout is discarded at boot (factory defaults).

## Typical session

1. Scan for service `7f1d0001-…`, connect, request MTU 247, bond (first time only).
2. Read Films, Presets, Status; subscribe to Status notifications.
3. Write `film:kodak`, `cap`, … and watch Status.
4. To fetch photos: write `wifi:1`, read the Wi-Fi characteristic, join that network
   (Android `WifiNetworkSpecifier`), then use the HTTP API on `http://192.168.4.1`
   (`/list`, `/photo?name=…&dir=…`). Write `wifi:0` when done (it also switches off
   by itself after the idle timeout).

## Limits

- No battery level (the ESP32-CAM board cannot measure it).
- An unbonded stranger can still open a connection while the window is closed (it
  cannot read or write anything protected and is dropped if it tries to bond).

## Photo transfer (Xfer)

Subscribe to Xfer notifications, then write one request (write with response):

| Request | Answer |
|---|---|
| `ls` | the loose photos in `/photos` as text lines `name<TAB>size\n` |
| `get:<name>` | the photo `name` (`/photos`, else `/roll`) |
| `log` | the camera's recent log (RAM ring, ~6 KB, lines prefixed `[min:sec]` uptime), as text (firmware 1.7.2+) |
| `stop` | abort the current transfer |

The answer is a stream of notifications `[type u8][seq u16 LE][payload]`:

| type | meaning | payload |
|---|---|---|
| 1 HEAD | first packet | `u32` total size (`0xFFFFFFFF` = unknown, for `ls`) |
| 0 DATA | file bytes, `seq` counts from 0 | up to MTU−6 bytes |
| 2 END | last packet | `u32` CRC32 (zlib) of all DATA bytes, `u32` byte count |
| 3 ERR | the request failed | `u8` code: 1 not found, 2 SD not ready |

The camera builds a packet once and re-sends it until the BLE stack accepts it, so
nothing is dropped; the phone still checks `seq`, the length and the CRC and asks again
on a mismatch. Only a trusted (bonded) link gets answers. One transfer at a time: a new
request replaces the running one.

The app uses `ds` to notice a new shot, fetches `digital_<ds>.jpg` and saves it to the
gallery; on connect it lists the photos and fetches those it has not saved yet.

## Rollback after an update (firmware 1.9.2+)

A firmware sent over the air runs **on trial** first. It is kept once a bonded phone has connected
(the app does that by itself after an update), or after 5 minutes with BLE advertising. Any reset
before that (a crash, or switching the camera off and on) starts the previous firmware again, so a
bad update can always be undone without the programming header: switch the camera off and on.
Firmware flashed over USB is not on trial. Code: `otaguard.ino`, `ota_hook.cpp`.
