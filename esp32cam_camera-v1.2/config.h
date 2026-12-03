#ifndef CONFIG_H
#define CONFIG_H

// ============================================================
// CONFIGURATION — edit these defaults as needed
// ============================================================

// Default Access Point credentials
#define DEFAULT_AP_SSID     "Charm-Cam"
#define DEFAULT_AP_PASSWORD "camera123"    // min 8 chars, or "" for open

// ------------------------------------------------------------
// SIMULATOR (no camera, no SD card) — for testing the BLE protocol, the phone
// app, the buttons and the Wi-Fi transfer on ANY ESP32 board (WROOM, S3, C3)
// while the real ESP32-CAM is unavailable. Not for the camera board.
//   - captures write a fake 96x72 JPEG to the internal flash (LittleFS)
//   - everything else (rolls, develop, presets, BLE, hotspot, HTTP) is real
// Build with: arduino-cli compile ... --build-property "build.extra_flags=-DFEATURE_SIM=1"
// Pins below are defaults per chip; override with -DSHUTTER_BTN_PIN=.. etc.
// ------------------------------------------------------------
#ifndef FEATURE_SIM
#define FEATURE_SIM 0
#endif

#if FEATURE_SIM
  // Simulator pins (buttons to GND; status LED = onboard LED if the board has one)
  #if CONFIG_IDF_TARGET_ESP32S3
    #define SHUTTER_BTN_PIN  GPIO_NUM_4
    #define SIM_FILM_PIN     GPIO_NUM_5
    #define SIM_WIFI_PIN     GPIO_NUM_6
    #define LED_FLASH_PIN    GPIO_NUM_7
  #elif CONFIG_IDF_TARGET_ESP32C3
    #define SHUTTER_BTN_PIN  GPIO_NUM_4
    #define SIM_FILM_PIN     GPIO_NUM_5
    #define SIM_WIFI_PIN     GPIO_NUM_6
    #define LED_FLASH_PIN    GPIO_NUM_7
  #else   // classic ESP32 (WROOM dev board)
    #define SHUTTER_BTN_PIN  GPIO_NUM_13
    #define SIM_FILM_PIN     GPIO_NUM_12
    #define SIM_WIFI_PIN     GPIO_NUM_3
    #define LED_FLASH_PIN    GPIO_NUM_4
  #endif
  #ifdef LED_BUILTIN
    #define STATUS_LED_PIN   LED_BUILTIN
  #else
    #define STATUS_LED_PIN   GPIO_NUM_2
  #endif
#else
// GPIO pins (AI-Thinker ESP32-CAM pinout)
#define SHUTTER_BTN_PIN  GPIO_NUM_13      // Button between GPIO13 and GND
#define LED_FLASH_PIN    GPIO_NUM_4       // Onboard flash LED
#define STATUS_LED_PIN   GPIO_NUM_33      // Onboard red status LED (active LOW)
#endif

// ------------------------------------------------------------
// OPTIONAL HARDWARE — set to 0 if the part is not fitted
// ------------------------------------------------------------

// Film / mode button (optional, off: the box has only the shutter): tact switch between FILM_BTN_PIN and GND.
//   short press : next film (blocked while a roll is in progress)
//   long press  : toggle analog / digital mode
// GPIO12 is a strapping pin: it must be LOW (or floating) at power-on, or the
// ESP32 fails to boot (1.8 V flash select). The firmware only enables the
// internal pull-up after boot, and releases it before every software restart.
// Do NOT hold the button while powering on, and do not add an external pull-up.
#ifndef FEATURE_BTN_FILM
#define FEATURE_BTN_FILM   0      // the box has one button (the shutter does everything)
#endif
#if FEATURE_SIM
#define FILM_BTN_PIN       SIM_FILM_PIN
#else
#define FILM_BTN_PIN       GPIO_NUM_12
#endif

// Wi-Fi button (optional, off: the box has only the shutter): tact switch between WIFI_BTN_PIN and GND.
//   short press            : turn the Wi-Fi hotspot on / off
//   hold 2 s, then release : toggle the flash on / off
//   hold BLE_PAIR_HOLD_MS  : open the BLE pairing window (if FEATURE_BLE)
// GPIO3 is the UART0 RX pin. The firmware only writes logs (see log.h) and
// never reads serial input, so the pin is free; the serial monitor just
// cannot send anything. Do not hold the button while flashing over USB-serial.
#ifndef FEATURE_BTN_WIFI
#define FEATURE_BTN_WIFI   0      // the box has one button (the shutter does everything)
#endif
#if FEATURE_SIM
#define WIFI_BTN_PIN       SIM_WIFI_PIN
#else
#define WIFI_BTN_PIN       GPIO_NUM_3
#endif

// ------------------------------------------------------------
// WI-FI ON DEMAND
// The hotspot is OFF at power-on (radio off = most of the battery saving)
// and is started from the app (or the optional Wi-Fi button). It switches itself off again after
// a period without HTTP activity.
// ------------------------------------------------------------
#ifndef WIFI_START_AT_BOOT
#define WIFI_START_AT_BOOT       0          // 1 = start the hotspot at boot (use if no Wi-Fi button is fitted)
#endif
#define WIFI_IDLE_TIMEOUT_MS     300000UL   // phone connected, but no HTTP request for this long -> off (5 min)
#define WIFI_NOCLIENT_TIMEOUT_MS 120000UL   // nobody connected at all -> off (2 min)

// The old browser UI (html_main.h, ~50 KB: film, roll, settings, gallery on http://192.168.4.1).
// The app does all of it over BLE, so it is off: the hotspot serves only what the app needs (/rolls,
// /list, /photo, /update) plus a short page linking the firmware update and the live view.
#ifndef FEATURE_WEB_UI
#define FEATURE_WEB_UI 0
#endif

// Captive portal: DNS answers every name with the camera's IP and unknown
// hosts are redirected to the UI, so phones offer to "sign in" to the network.
#ifndef FEATURE_CAPTIVE_PORTAL
#define FEATURE_CAPTIVE_PORTAL 1
#endif
// mDNS name: http://charmcam.local
#ifndef FEATURE_MDNS
#define FEATURE_MDNS 1
#endif
#define MDNS_HOSTNAME "charmcam"

// ------------------------------------------------------------
// BLUETOOTH LE (control channel for the phone app)
// Pair once, then the app can read status, change film / mode / flash,
// edit the film presets, trigger the shutter and ask the camera to start
// its Wi-Fi hotspot with a one-time password. See docs/ble-protocol.md.
//
// New phones can only bond while the pairing window is open: hold the
// shutter for BLE_PAIR_HOLD_MS (or the optional Wi-Fi button, if fitted).
// ------------------------------------------------------------
#ifndef FEATURE_BLE
#define FEATURE_BLE 1
#endif
#define BLE_DEVICE_NAME     "Charm-Cam"
#define BLE_PAIR_HOLD_MS    6000UL     // shutter (or Wi-Fi button) hold that opens the pairing window
#ifndef BLE_PAIR_WINDOW_MS
#define BLE_PAIR_WINDOW_MS  60000UL    // how long new bonds are accepted
#endif
#ifndef BLE_PAIR_AT_BOOT
#define BLE_PAIR_AT_BOOT    0          // 1 = open the pairing window at every boot (development)
#endif
// Firmware version, reported in the BLE status (`fw`). Bump it for every firmware change the app
// should offer as an update: tools/bundle_firmware.sh copies the build and this version into the app.
#define FW_VERSION "1.9.3"

// OTA rollback guard (otaguard.ino): a new firmware is kept once a bonded phone has been connected
// for OTA_CONFIRM_PHONE_MS of uptime, or after OTA_CONFIRM_MS with BLE advertising; a reset before
// that boots the previous firmware again.
#define OTA_CONFIRM_PHONE_MS  5000UL
#define OTA_CONFIRM_MS        300000UL

#define BLE_ADV_INTERVAL_MS 1000       // advertising interval (longer = less power, slower to find)
// Standby (power.ino): the link stays up but slow. Connection interval in 1.25 ms units,
// supervision timeout in 10 ms units; the timeout must exceed (1 + latency) * max interval * 2.
#define BLE_STANDBY_CONN_MIN 80        // 100 ms
#define BLE_STANDBY_CONN_MAX 160       // 200 ms
#define BLE_STANDBY_LATENCY  4         // may skip 4 connection events when it has nothing to send
#define BLE_STANDBY_TIMEOUT  600       // 6 s
#define BLE_AWAKE_CONN_MIN   12        // 15 ms: asked for again on wake (transfers need it fast)
#define BLE_AWAKE_CONN_MAX   24        // 30 ms
#define BLE_AWAKE_TIMEOUT    400       // 4 s
#define STANDBY_CPU_MHZ      80        // lowest clock that keeps the BLE controller running
#define STANDBY_LOOP_DELAY_MS 20       // main loop pace in standby
#define SD_MIN_FREE_MB       2         // below this the shutter refuses (a photo is < 0.5 MB)
// Pro mode (pro.ino). The OV2640 counts exposure in lines; one line at the 20 MHz sensor clock is
// about this long (an estimate from the sensor timing, to be checked against a measurement).
#define EXP_LINE_US          60
// Live view / webcam (stream.ino), port 81 on the hotspot. Size index as PHOTO_SIZE_ID (1 = VGA).
#define STREAM_SIZE_DEFAULT  1
#define STREAM_JPEG_QUALITY  12        // smaller frames = more frames per second over Wi-Fi
// Battery level (battery.ino). A MAX17048 fuel gauge on the camera bus is found by itself; a
// divider needs a free ADC pin (none on a stock AI-Thinker: e.g. GPIO33 after removing the red LED).
#ifndef BATTERY_ADC_PIN
#define BATTERY_ADC_PIN      -1
#endif
#define BATTERY_DIVIDER_X100 200       // 100k / 100k divider: battery = pin voltage x 2
#define BATTERY_READ_MS      30000UL
#define BATTERY_LOW_WIFI_PCT 10        // below: no hotspot (it draws ~0.5 W more)
#define BATTERY_CRITICAL_PCT 5         // below: red LED warning, standby after 5 s
#define NIGHT_XCLK_MHZ       5         // night mode sensor clock (the idle clock: known to keep streaming)
#define PRO_LOCK_SETTLE_MS   1500      // AE/AWB lock: let auto exposure settle this long after a wake

// 1 = text log on UART0 TX (GPIO1) at 115200 baud, 0 = silent (see log.h)
#ifndef DEBUG_LOG
#define DEBUG_LOG 1
#endif

// Camera model: AI-THINKER
#define PWDN_GPIO_NUM    32
#define RESET_GPIO_NUM   -1
#define XCLK_GPIO_NUM     0
#define SIOD_GPIO_NUM    26
#define SIOC_GPIO_NUM    27
#define Y9_GPIO_NUM      35
#define Y8_GPIO_NUM      34
#define Y7_GPIO_NUM      39
#define Y6_GPIO_NUM      36
#define Y5_GPIO_NUM      21
#define Y4_GPIO_NUM      19
#define Y3_GPIO_NUM      18
#define Y2_GPIO_NUM       5
#define VSYNC_GPIO_NUM   25
#define HREF_GPIO_NUM    23
#define PCLK_GPIO_NUM    22

// Roll / button constants
#define ROLL_SIZE       36
#define DEBOUNCE_MS     50      // ignore bounces shorter than this (ms)
#define LONG_PRESS_MS   2000    // hold >= this for the long-press action (optional buttons)
#define HOLD_FLASH_MS   2000    // shutter held this long, then released: flash on / off
#define HOLD_FILM_MS    4000    // shutter held this long, then released: next film / look
#define SHUTTER_CONFIRM_MS 10   // the shutter pin must still be low after this to count as a press

// JPEG save rotation (EXIF orientation tag injected at save time — no decode overhead)
//   1 = no rotation (default)
//   3 = 180°
//   6 = 90° CW  (rotate right)
//   8 = 90° CCW (rotate left)
#define CAPTURE_ROTATION  6

#endif
