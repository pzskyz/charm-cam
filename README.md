# Charm-Cam

<p align="center">
  <img src="Gallery/Charm-Cam-Main.png" alt="Charm-Cam held in hand" width="600" />
</p>

<p align="center">
  <img src="Charm-Cam-reveal.gif" alt="Charm-Cam in action" width="600" />
</p>

[![Built with Claude](https://img.shields.io/badge/Built_with-Claude-D97757?logo=anthropic&logoColor=white)](https://claude.com)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

> Built in collaboration with [Claude](https://claude.com)

A Wi-Fi enabled point-and-shoot camera built for the AI-Thinker ESP32-CAM.

Charm-Cam turns the ESP32-CAM into a small standalone camera with a built-in web UI, SD card storage, analog film-roll simulation, digital mode, physical shutter support, and OTA firmware updates — designed to feel like a keychain charm you carry around and snap with.

> **Firmware 1.9.3+:** the camera is run from the Android app (`app/`, over Bluetooth LE). The old
> browser UI described below is off by default (`FEATURE_WEB_UI 0` in `config.h`, saves ~60 KB);
> the hotspot then serves only what the app needs (`/rolls`, `/list`, `/photo`, `/update`), the
> live view on port 81 and a short page at `http://192.168.4.1`. Set `FEATURE_WEB_UI 1` to get the
> browser UI back.

## Features

- Access Point mode with configurable SSID and password
- Web UI for shooting, gallery viewing, archive browsing, and settings
- Two camera modes:
  - **Analog mode**: load a film, shoot up to 36 frames, then develop the roll
  - **Digital mode**: unlimited direct-to-gallery captures
- Physical shutter button support on GPIO13
- SD card image storage
- Developed roll archive storage by roll folder, with auto-incrementing roll numbers preserved across reboots
- Rename developed rolls from the web UI
- Delete individual saved photos and entire developed rolls from the web UI
- Toggleable flash for captures
- EXIF orientation tag injected at save time (zero-cost rotation, no re-encode)
- Persistent settings and roll state using ESP32 Preferences
- OTA firmware update page
- LED feedback for status, warnings, roll full, and new roll loaded

## Sample photos

Frames captured with Charm-Cam, straight from the SD card with no post-processing.

<table>
  <tr>
    <td><img src="Gallery/ilford_7.jpg"  alt="Ilford roll — frame 7"  width="220" /></td>
    <td><img src="Gallery/ilford_8.jpg"  alt="Ilford roll — frame 8"  width="220" /></td>
    <td><img src="Gallery/ilford_12.jpg" alt="Ilford roll — frame 12" width="220" /></td>
    <td><img src="Gallery/ilford_19.jpg" alt="Ilford roll — frame 19" width="220" /></td>
  </tr>
  <tr>
    <td><img src="Gallery/ilford_24.jpg" alt="Ilford roll — frame 24" width="220" /></td>
    <td><img src="Gallery/ilford_25.jpg" alt="Ilford roll — frame 25" width="220" /></td>
    <td><img src="Gallery/ilford_36.jpg" alt="Ilford roll — frame 36" width="220" /></td>
    <td><img src="Gallery/kodak_16.jpg"  alt="Kodak roll — frame 16"  width="220" /></td>
  </tr>
</table>

## App

*(With `FEATURE_WEB_UI 1` only, see the note at the top.)* The whole interface runs on the ESP32-CAM itself — no cloud, no companion app, no internet required. Connect to the camera's Wi-Fi hotspot, open `http://192.168.4.1` in any browser (phone, tablet, laptop), and you get a self-contained film-camera UI styled in amber-on-black.

<table>
  <tr>
    <td width="280" valign="top"><img src="Gallery/screenshots/cam.PNG" alt="Capture screen" width="260" /></td>
    <td valign="top">
      <h3>Capture</h3>
      <p>The main shooting screen. Shows the live viewfinder, the loaded film stock (here: <em>Ilford</em>), the frame counter, frames remaining, and the big amber shutter button. The <strong>Develop Roll</strong> action below moves all exposures into the archive and resets the roll. Top bar carries the <em>Charm-Cam / OV2640</em> wordmark, a <em>READY</em> status pill, and quick access to gallery and settings.</p>
    </td>
  </tr>
  <tr>
    <td width="280" valign="top"><img src="Gallery/screenshots/rolls.PNG" alt="Load Film screen" width="260" /></td>
    <td valign="top">
      <h3>Load Film</h3>
      <p>Pick the film stock for the next roll. Eight presets are included — <em>Natural, Kodak, Ilford, Velvia, Faded, Cyanotype, Redscale, X-Pro</em> — each shown as a film canister with a short personality description. Picking one starts a fresh 36-exposure roll.</p>
    </td>
  </tr>
  <tr>
    <td width="280" valign="top"><img src="Gallery/screenshots/gallery.PNG" alt="Roll Archive screen" width="260" /></td>
    <td valign="top">
      <h3>Roll Archive</h3>
      <p>Every developed roll, with its frame count and folder name (<code>rNN_filmname</code>). Each row has <strong>Rename</strong> and <strong>Delete</strong> actions so you can curate the archive without touching the SD card. The top buttons jump back to the camera or load a new roll.</p>
    </td>
  </tr>
  <tr>
    <td width="280" valign="top"><img src="Gallery/screenshots/images.PNG" alt="Developed Roll view" width="260" /></td>
    <td valign="top">
      <h3>Developed Roll</h3>
      <p>The contact-sheet view for a single developed roll. Browse all frames, tap any thumbnail to view full size, or remove the whole roll with <strong>Delete Roll</strong>. <strong>Rename</strong> lets you replace the auto-generated <code>rNN_filmname</code> name with something meaningful (e.g. <em>"Prague Saturday"</em>).</p>
    </td>
  </tr>
  <tr>
    <td width="280" valign="top"><img src="Gallery/screenshots/settings.PNG" alt="Settings screen" width="260" /></td>
    <td valign="top">
      <h3>Settings</h3>
      <p>Switch between <strong>Analog</strong> (36-shot rolls + developing) and <strong>Digital</strong> (direct-to-gallery) modes, toggle the flash LED, and change the AP name and password. Settings persist across reboots in NVS. <strong>Firmware Update</strong> opens the OTA upload page.</p>
    </td>
  </tr>
</table>

## The finished Charm-Cam

3D-printed in orange and black, just barely bigger than a thumbnail, with the same form-factor DNA as the analog point-and-shoot cameras that inspired it — built to live on a keychain.

<p align="center">
  <img src="Gallery/Charm-Cam-Key.png" alt="Charm-Cam hanging from a keychain, outdoors" width="400" />
</p>

<table>
  <tr>
    <td><img src="Gallery/Charm-Cam-analog.png"  alt="Charm-Cam alongside Zenit, Minolta, and Mamiya film cameras" width="380" /></td>
    <td><img src="Gallery/Charm-Cam-analog2.png" alt="Side view of the Charm-Cam next to the same vintage lineup" width="380" /></td>
  </tr>
</table>

## Hardware

**Total cost: roughly $20 USD** for all electronic parts shipped from AliExpress (excluding the printed enclosure, which is a few grams of filament).

Designed for:

- AI-Thinker ESP32-CAM with OV2640 camera module — [buy on AliExpress](https://www.aliexpress.com/item/1005006385419669.html)  
  <a href="https://www.aliexpress.com/item/1005006385419669.html"><img src="Gallery/ESP.png" alt="AI-Thinker ESP32-CAM with OV2640" width="250" /></a>
- Battery — 3.7 V Li-Po cell, optimal dimensions **39 × 26 × 4.5 mm** to fit the enclosure. The prototype uses a **502040 350 mAh** cell (40 × 20 × 5 mm) — [buy on AliExpress](https://www.aliexpress.com/item/32986051711.html)  
  <a href="https://www.aliexpress.com/item/32986051711.html"><img src="Gallery/Battery.png" alt="502040 3.7V 350mAh Li-Po battery" width="250" /></a>
- USB C Charging board — [buy on AliExpress](https://www.aliexpress.com/item/1005009974716402.html)  
  <a href="https://www.aliexpress.com/item/1005009974716402.html"><img src="Gallery/Batteryboard.png" alt="USB-C lithium battery charging module" width="250" /></a>
- Flat on/off switch — **ESP1010 side-actuated slide switch** — [buy on AliExpress](https://www.aliexpress.com/item/1005007537444508.html)  
  <a href="https://www.aliexpress.com/item/1005007537444508.html"><img src="Gallery/Switch.png" alt="ESP1010 side-actuated slide switch" width="250" /></a>
- Momentary shutter button — **6 × 6 × 6 mm SMD tact switch**, connected between GPIO13 and GND — [buy on AliExpress](https://www.aliexpress.com/item/1005007046105681.html)  
  <a href="https://www.aliexpress.com/item/1005007046105681.html"><img src="Gallery/Button.png" alt="6x6x6 mm SMD tact switch" width="250" /></a>
- microSD card

### 3D printable enclosure

All case files live in [3D Files/](3D%20Files/) — ready-to-print meshes plus the editable CAD source so you can modify the design:

- `Charm-Cam-Front-v1.stl` / `Charm-Cam-Back-v1.stl` — main body halves
- `Charm-Cam-Cage-v1.stl` — internal frame holding the ESP32-CAM and battery
- `Charm-Cam-ESP-Cover-v1.stl` — module cover
- `Charm-Cam-Lens-v1.stl` — lens bezel
- `Charm-Cam-Parts-Holder-v1.stl` — print-bed jig for small parts
- `Charm-Cam-v1-PrintFILE.3mf` — pre-arranged print plate (PrusaSlicer / Bambu Studio)
- `Charm-Cam-Fusion360.f3d` — **editable Fusion 360 source**, open this to tweak dimensions, change cut-outs, or remix the design

<table>
  <tr>
    <td><img src="Gallery/Body.png"     alt="Charm-Cam assembled body"      width="360" /></td>
    <td><img src="Gallery/exploded.png" alt="Charm-Cam exploded parts view" width="360" /></td>
  </tr>
</table>

### Wiring

<p align="center">
  <img src="Gallery/wiring.png" alt="Charm-Cam wiring diagram" width="700" />
</p>

- **USB-C charging board** → ESP32-CAM `5V` / `GND` (power in, with the slide switch breaking the 5V line)
- **Li-Po battery** → charging board `B+` / `B-`
- **ESP1010 slide switch** → in-line on the 5V rail between charging board and ESP32-CAM (cuts power when off)
- **6×6×6 tact button** → ESP32-CAM `GPIO13` ↔ `GND` (the firmware uses `INPUT_PULLUP`, no external resistor needed)
- Onboard **flash LED** (GPIO4) and **status LED** (GPIO33) are already on the ESP32-CAM board

### Pin usage

- **GPIO13**: the shutter button, the only button the camera needs (see "The shutter button" below)
- **GPIO12**: film / mode button (optional, off by default: `FEATURE_BTN_FILM` in `config.h`)
- **GPIO3** (UART RX): Wi-Fi / flash button (optional, off by default: `FEATURE_BTN_WIFI` in `config.h`)
- **GPIO4**: flash LED
- **GPIO33**: red status LED (active LOW)

Keep **5V, GND, U0T (GPIO1), U0R (GPIO3) and IO0** reachable inside the case (a small header or pads):
updates normally go over the air from the app, but a firmware that does not start can only be
recovered over USB-serial.

## How it works

### Analog mode

- Load a film roll from the web UI
- Capture up to 36 photos
- When the roll is full, the flash LED blinks quickly 3 times
- Develop the roll from the app (or the web UI)
- Developed rolls are stored in archive folders on the SD card

### Digital mode

- No film loading required
- No 36-frame limit
- Captured images are saved directly to the gallery

### The shutter button

One button does everything; the rarely used functions are holds, so a tap is always a photo.

- **Tap**: photo. The frame is taken the moment the button goes down (no shutter lag) and saved when it comes up.
- **Hold 2 s, release** (red LED ticks once at 2 s): flash on / off.
- **Hold 4 s, release** (two red ticks at 4 s): next film (analog: only while the roll has no frames; digital: next look).
- **Hold 6 s** (5 fast red blinks): open the BLE pairing window for a new phone.
- A hold saves no photo and uses no film frame (the frame taken at the press is dropped).
- A press during the self-timer count only cancels it.
- If no film is loaded in analog mode, a tap blinks the status LED 3 times as a warning.
- Developing a roll, switching analog / digital and the Wi-Fi hotspot are in the app.

### Film / mode button (optional, GPIO12, off by default)

A second tact switch between **GPIO12 and GND** (no external resistor). Set `FEATURE_BTN_FILM` to `1` in `config.h` if it is fitted.

- **Short press**: load the next film (new roll). The red LED blinks N times (N = film number in the list), then the flash LED lights for 1 s. Ignored (3 red blinks) in digital mode or while a roll is in progress — develop it first with a long press on the shutter.
- **Long press (2 seconds)**: toggle analog / digital mode. Flash LED: 1 long blink = analog, 2 short blinks = digital.

### Wi-Fi button (optional, GPIO3) and Wi-Fi on demand

The Wi-Fi hotspot is **off at power-on** — the radio is the biggest battery drain, and the camera shoots fine without it. The app starts it over BLE. An optional third tact switch between **GPIO3 and GND** (`FEATURE_BTN_WIFI` `1`) controls it too:

- **Short press**: hotspot on / off. Status LED: 2 short blinks = on, 1 long blink = off. While the hotspot is on, the red LED gives a short heartbeat every 3 s.
- **Hold 2 seconds, then release**: flash on / off. Flash LED blinks = enabled, red LED blinks = disabled. The red LED ticks once when the 2 s point is reached.
- **Hold 6 seconds** (BLE builds): open the BLE pairing window (5 fast red blinks), see below.

The hotspot turns itself off after **2 minutes with nobody connected**, or **5 minutes without activity** once a phone is connected (an idle open browser tab does not count). Tune `WIFI_NOCLIENT_TIMEOUT_MS` / `WIFI_IDLE_TIMEOUT_MS` in `config.h`.

Once connected, a captive-portal prompt should offer to open the UI; otherwise browse to `http://192.168.4.1` or `http://charmcam.local` (`FEATURE_CAPTIVE_PORTAL`, `FEATURE_MDNS`).

Without the app and without a Wi-Fi button, set `WIFI_START_AT_BOOT` to `1` to get the old always-on-at-boot behaviour (it still switches off after the idle timeout; changing settings or OTA restarts bring it back automatically).

> GPIO3 is also the UART RX pin. The firmware only *writes* logs (see "Logging" below) and never reads serial input, so the pin is free. Do not hold the button while flashing over USB-serial.

### Bluetooth LE and the phone app

The camera advertises over BLE (`FEATURE_BLE`, on by default). A paired phone can read the status, switch film / mode / flash, trigger the shutter, **edit the film presets** (stored on the camera, factory defaults in `films.h`) and ask the camera to start its Wi-Fi hotspot with a **one-time random password** that only the paired phone receives. Photos still travel over Wi-Fi.

Pairing is "just works", so new phones can only bond while the **pairing window** is open: hold the Wi-Fi button for 6 s (window stays open 60 s, one bond per window). Full protocol for app developers: [docs/ble-protocol.md](docs/ble-protocol.md).

The Android app in [`app/`](app/README.md) (Flutter) connects over BLE, downloads photos over the one-time hotspot and **develops** them on the phone: a library of about 115 looks (including the Li and Ka packs), per-preset intensity, your own presets, matching the look of a reference photo, and developing any photo from the phone's gallery.

### Logging and the IRAM limit

With Wi-Fi + camera + SD + BLE the ESP32's IRAM is nearly full (about **2 KB free**). The Arduino `Serial` object links the UART driver (~2.7 KB of IRAM) and made the BLE build fail to link (`iram0_0_seg overflowed`), so the firmware logs through `LOG` (`log.h`): the same text on UART0 TX (GPIO1) at 115200 baud, written via the chip ROM, with no serial *input*. `DEBUG_LOG 0` silences it. Keep this in mind when adding features: anything that pulls in more IRAM-resident driver code (e.g. the RMT-based `neopixelWrite`) may no longer link; prefer bit-banging for a single WS2812 LED.

> GPIO12 is an ESP32 strapping pin. **Do not hold the button while powering on**, and do not add an external pull-up, or the board will not boot.

Film looks are defined in firmware (`films.h`) and applied by the camera itself, so they work without opening the web UI. The active preset table is stored in NVS and falls back to the factory defaults in `films.h`.

## Building for the ESP32-CAM

    arduino-cli compile -b esp32:esp32:esp32cam esp32cam_camera-v1.2

The sketch ships its own `partitions.csv` (two 1.875 MB app slots for OTA since firmware 1.7.1; earlier
builds had 1.5 MB slots: a camera still on that table needs one USB flash, OTA cannot change it). Do **not** build
with `PartitionScheme=min_spiffs`: on the AI-Thinker board that layout left the 4 MB PSRAM
unrecognised at boot (measured: `psramFound()` was false), which capped photos at 640x480.
With this layout PSRAM is found and the app offers sizes up to 1600x1200.

## Simulator (test without an ESP32-CAM)

`FEATURE_SIM` builds the same firmware for a plain ESP32 / ESP32-S3 / ESP32-C3 board
(no camera, no SD card). Captures write a fake 96x72 JPEG to the internal flash
(LittleFS), everything else is the real code: rolls, develop, presets, BLE pairing and
commands, hotspot, HTTP API. Use it to test the phone app and the buttons while the
camera board is unavailable. It proves nothing about the camera, the SD card, GPIO12
at boot or the IRAM budget of the real board.

    # classic ESP32 dev board (WROOM)
    arduino-cli compile -b esp32:esp32:esp32:PartitionScheme=min_spiffs \
      --build-property "compiler.cpp.extra_flags=-DFEATURE_SIM=1" esp32cam_camera-v1.2
    # ESP32-S3 / C3 (CDCOnBoot=cdc: logs on the native USB port)
    arduino-cli compile -b esp32:esp32:esp32s3:CDCOnBoot=cdc,PartitionScheme=min_spiffs ... (same flag)

Default pins (buttons between pin and GND; see `config.h`, override with `-DSHUTTER_BTN_PIN=..`):

| Chip | Shutter | Film | Wi-Fi/pairing | Flash LED | Status LED |
|---|---|---|---|---|---|
| ESP32 | 13 | 12 | 3 | 4 | `LED_BUILTIN` (2) |
| S3 / C3 | 4 | 5 | 6 | 7 | `LED_BUILTIN` |

Logs use `Serial` in this mode (115200). For a board with no buttons at all, add
`-DBLE_PAIR_AT_BOOT=1 -DBLE_PAIR_WINDOW_MS=2000000000UL` to the extra flags: the pairing
window then opens at every boot and stays open until a phone has bonded.

Tested end to end on an ESP32-C3 (native USB) + Android 15 phone: BLE pairing, film change,
shutter, develop, hotspot join, roll listing and photo download into the gallery. Without buttons you can still do everything
from the app: pairing needs the 6 s button hold, or build with `-DBLE_PAIR_AT_BOOT=1`
(also add it to the extra flags) to open the pairing window at every boot.

## Storage layout

Images are saved on the microSD card.

Typical folder structure:

- `/roll/` - current undeveloped analog roll
- `/photos/` - developed rolls and digital captures
- `/photos/rNN_filmname/` - one developed analog roll archive folder (NN is an auto-incrementing roll counter persisted in NVS)

## Web interface

After boot, the ESP32-CAM creates its own Wi-Fi hotspot.

Default settings:

- **SSID**: `Charm-Cam`
- **Password**: `camera123`

Connect to the hotspot and open the device IP shown in Serial Monitor, typically:

- `http://192.168.4.1`

From the web UI you can:

- capture photos
- load film
- develop rolls
- browse gallery and roll archive
- rename developed rolls
- delete saved photos or whole developed rolls
- switch between analog and digital mode
- toggle the flash on or off
- change hotspot name and password
- open the OTA firmware update page

## Build guide

End-to-end instructions to go from zero to a working Charm-Cam.

### What you need before starting

- All parts from the [Hardware](#hardware) list — **~$20 USD total** from AliExpress
- A 3D printer (or a print service) for the enclosure
- A computer with a USB port
- A USB cable suitable for your flashing setup (see step 5)
- Basic soldering iron + thin wire (28–30 AWG works well)
- Roughly **2–3 hours** of build time (excluding the print)

### 1. Print the enclosure

Open [`3D Files/Charm-Cam-v1-PrintFILE.3mf`](3D%20Files/Charm-Cam-v1-PrintFILE.3mf) in PrusaSlicer or Bambu Studio — the plate is already arranged. If you prefer to arrange manually, use the individual `.stl` files in [3D Files/](3D%20Files/).

Recommended print settings:

- **Material**: PLA or PETG
- **Layer height**: 0.16 mm (or 0.2 mm if you're in a hurry)
- **Walls**: 3 perimeters
- **Infill**: 20 % grid or gyroid
- **Supports**: only where the slicer suggests them — the parts are designed to print mostly support-free
- **Print time**: ~3–5 hours depending on slicer/printer

Once printed, dry-fit the ESP32-CAM into the cage and check the lens bezel slides onto the camera module before soldering anything.

### 2. Install the Arduino IDE

Download Arduino IDE 2.x from [arduino.cc/en/software](https://www.arduino.cc/en/software) and install it. Launch it once to let it create its `Arduino` folder in your Documents.

### 3. Install ESP32 board support

1. Open **File → Preferences**.
2. In **Additional boards manager URLs**, paste:
   ```
   https://raw.githubusercontent.com/espressif/arduino-esp32/gh-pages/package_esp32_index.json
   ```
   (Multiple URLs go on separate lines.)
3. **Tools → Board → Boards Manager…** → search **`esp32`** → install **"esp32" by Espressif Systems** (latest stable, 2.x or newer).

### 3b. Install the BLE library

Open **Sketch → Include Library → Manage Libraries…**, search **`NimBLE-Arduino`** (by h2zero) and install version **2.x** (built and tested with 2.5.2). Not needed if you set `FEATURE_BLE` to `0` in `config.h`.

Command line equivalent: `arduino-cli lib install NimBLE-Arduino`.

### 4. Download the project

Either:

- Click **Code → Download ZIP** on this GitHub page and unzip it, or
- Clone with git:
  ```
  git clone https://github.com/FRSname/charm-cam.git
  ```

### 5. Open the project

In Arduino IDE: **File → Open…** and pick [`esp32cam_camera-v1.2/esp32cam_camera-v1.2.ino`](esp32cam_camera-v1.2/esp32cam_camera-v1.2.ino). The other `.ino`, `.h`, and `config.h` files in the same folder will open as tabs alongside it.

### 6. Configure the board

In the **Tools** menu, set:

- **Board** → *ESP32 Arduino → AI Thinker ESP32-CAM*
- **Partition Scheme** → *Minimal SPIFFS (1.9MB APP with OTA / 190KB SPIFFS)*  
  *(Required for OTA — the default partition has no OTA slot.)*
- **CPU Frequency** → *240MHz*
- **Flash Mode** → *QIO*
- **Flash Frequency** → *80MHz*
- **Upload Speed** → *115200* (raise later if reliable)

### 7. Connect the ESP32-CAM for flashing

The bare AI-Thinker ESP32-CAM has **no USB** — you need one of:

- **ESP32-CAM-MB baseboard** (recommended) — plugs onto the ESP32-CAM pins, exposes a USB-C/micro-USB port, and handles the auto-reset-into-flashing-mode dance for you. No jumpers needed.
- **USB-to-TTL adapter** (CP2102, CH340, FT232) — wire it manually:
  - Adapter `5V` → ESP32-CAM `5V`
  - Adapter `GND` → ESP32-CAM `GND` *and* ESP32-CAM `GPIO0` (jumper GPIO0 to GND to enter flash mode)
  - Adapter `TX` → ESP32-CAM `U0R`
  - Adapter `RX` → ESP32-CAM `U0T`
  - Press the on-board **RST** button just before upload starts. Remove the GPIO0 jumper after flashing.

Plug it into your computer and confirm the COM port appears in **Tools → Port**.

### 8. Flash the firmware

1. Select the COM port assigned to your adapter / baseboard.
2. Click **Upload** (the right arrow icon).
3. Wait through compile + upload. The first build takes a couple of minutes; subsequent ones are faster.
4. Open **Tools → Serial Monitor** at **115200 baud**. You should see:
   ```
   Charm-Cam starting...
   >> STEP 1: WiFi AP...
   Hotspot: Charm-Cam — connect and go to http://192.168.4.1
   ```

Test the firmware *before* you solder anything into the case — easier to fix issues now.

### 9. Test the web UI

1. On your phone or laptop, connect to the Wi-Fi network **`Charm-Cam`** (password `camera123`).
2. Open **http://192.168.4.1** in a browser.
3. Load a film, take a shot. Confirm it appears in the gallery.
4. If anything is broken, fix it before assembly. Re-flash as needed.

### 10. Wire the components

With the ESP32-CAM out of the baseboard, follow the diagram in [Wiring](#wiring). In order:

1. Solder the **6×6×6 tact button** between ESP32-CAM `GPIO13` and `GND`. Keep wires short and route them along the cage.
2. Solder a wire from the USB-C charging board **OUT+** to one terminal of the **ESP1010 slide switch**, then from the other switch terminal to ESP32-CAM **5V**. The switch breaks the 5V rail.
3. Solder USB-C charging board **OUT−** to ESP32-CAM **GND**.
4. Solder the **Li-Po battery** wires to the charging board **B+** (red) and **B−** (black). Double-check polarity — reversed Li-Po can vent or catch fire.
5. Insert a **microSD card** into the ESP32-CAM slot.

### 11. Assemble

1. Seat the ESP32-CAM into the printed **Cage** part. The lens points through the front opening.
2. Place the **Lens bezel** over the OV2640 module.
3. Tuck the battery into its slot in the Cage.
4. Position the USB-C charging board, switch, and shutter button so they line up with their cutouts in the **Front/Back** halves.
5. Sandwich the front and back together. The press-fit should hold them; add a dab of glue at the seam if needed.

### 12. First power-on

1. Charge the battery via the USB-C port until the charging LED indicates full.
2. Flip the slide switch to **ON**.
3. Watch for 2 short red blinks = ready (the flash LED stays dark at power-on). For a step-by-step boot trace set `BOOT_STEP_BLINK` to `1` (the flash LED then blinks 1× → 6× through the boot).
4. Connect to the `Charm-Cam` Wi-Fi, open the UI, take your first shot.

Congratulations — you've built a Charm-Cam.

## OTA updates

After the first wired flash, you can update the firmware wirelessly via the **Firmware Update** page in Settings (the OTA path).

### Producing the OTA binary

1. In Arduino IDE: **Sketch → Export Compiled Binary**.
2. Find the binary in the sketch folder — use the file named `esp32cam_camera-v1.2.ino.bin` (the **plain** one, not `merged`, `bootloader`, or `partitions`).

### Uploading via OTA

1. Connect to the `Charm-Cam` Wi-Fi.
2. Open Settings → **Firmware Update**.
3. Choose the `.ino.bin` file and upload.
4. The device reboots into the new firmware automatically.

### If OTA fails

- Wrong partition scheme — re-flash via USB with **Minimal SPIFFS** selected.
- Binary too large for the OTA app slot — strip unused features or use a larger-app partition.
- You uploaded the wrong file — use `*.ino.bin`, not `*.merged.bin` / `*.bootloader.bin` / `*.partitions.bin`.

## Power notes

ESP32-CAM boards are sensitive to weak power supplies.

For stable behavior:

- use a good USB cable
- use a solid 5V power source
- avoid unstable or low-current adapters

Brownout or boot issues are often power related. The firmware also lowers Wi-Fi TX power to `8.5 dBm` to reduce brownout risk on marginal supplies.

## Project files

The current firmware lives in [esp32cam_camera-v1.2/](esp32cam_camera-v1.2/) and is split across:

- `esp32cam_camera-v1.2.ino` - main sketch (setup, loop, globals, shutter button handling)
- `config.h` - pin definitions, default credentials, roll size, button timing, capture rotation
- `html_main.h` - main web UI (PROGMEM)
- `html_ota.h` - OTA update page (PROGMEM)
- `camera.ino` - OV2640 camera init
- `storage.ino` - SD card, file ops, roll logic, capture, EXIF rotation
- `persistence.ino` - NVS load/save for settings and roll state
- `handlers.ino` - HTTP request handlers and route registration
- `led.ino` - status and flash LED helpers

A separate `diag_test/` sketch is included for hardware diagnostics.

## Notes

- Settings and roll state are saved in non-volatile storage and survive reboot
- The SD card is required for saving photos and roll archives
- The UI is designed around a film-camera workflow, even when digital mode is enabled

## Trademarks & brand assets

The film canister SVGs in [Filmrolls/](Filmrolls/) reproduce visual elements (logos, color palettes, typography) inspired by real film stocks (Kodak, Ilford, Velvia, etc.). These are included for aesthetic purposes only. All trademarks and brand identities belong to their respective owners. This project is not affiliated with, endorsed by, or sponsored by any film manufacturer.

## License

Released under the [MIT License](LICENSE) — free to use, modify, and distribute. This is a free hobby project; no warranty.


## Build flags for the SD card (optional)

`esp32cam_camera-v1.2/sd_ssr_wrap.cpp` tolerates microSD cards whose status register cannot be read.
It only takes effect when the firmware is linked with

    arduino-cli compile ... --build-property "compiler.c.elf.extra_flags=-Wl,--wrap=sdmmc_init_sd_ssr -Wl,--wrap=sdmmc_check_scr"

Without the flags the wrapper is unused and nothing changes. Camera start-up recovery (sensor power
cycle, control-bus release, slower clock fallback), `CAMERA_GRAB_LATEST`, SD clock fallback and the
persistent digital photo counter follow techniques from github.com/jacey00001/charm-cam.
