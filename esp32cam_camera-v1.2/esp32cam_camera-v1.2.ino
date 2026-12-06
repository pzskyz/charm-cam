/**
 * Charm-Cam — ESP32-CAM Point & Shoot Camera  v1.2
 * Hardware: AI-Thinker ESP32-CAM + OV2640 + Baseboard
 * Features: Shutter button, SD card save, WiFi web server,
 *           analog/digital modes, OTA updates
 *
 * File layout:
 *   config.h        — Pin definitions, constants
 *   html_main.h     — Main UI (PROGMEM)
 *   html_ota.h      — OTA update page (PROGMEM)
 *   persistence.ino  — NVS load / save (settings + roll state)
 *   led.ino          — Status & flash LED helpers
 *   films.h          — Factory film presets (sensor ISP settings)
 *   buttons.h        — Short/long press detection
 *   controls.ino     — Shutter, film/mode and Wi-Fi button actions
 *   wifi.ino         — On-demand hotspot, captive portal, mDNS, idle timeout
 *   ble.ino          — BLE control channel (NimBLE): status, commands, presets
 *   actions.h        — Shared action results (buttons + BLE)
 *   log.h            — LOG: UART0 TX logging without HardwareSerial (saves IRAM)
 *   camera.ino       — OV2640 camera init, film look
 *   storage.ino      — SD card, file ops, roll logic, capture
 *   handlers.ino     — HTTP request handlers & route registration
 */

#include "Arduino.h"
#include "FS.h"
#include "config.h"
#if FEATURE_SIM
#include "LittleFS.h"
#define SD_MMC LittleFS   // simulator: internal flash plays the SD card
#else
#include "esp_camera.h"
#include "SD_MMC.h"
#include "esp_http_server.h"   // live view (stream.ino)
#endif
#include "WiFi.h"
#include "WebServer.h"
#include <DNSServer.h>
#include <ESPmDNS.h>
#include <Update.h>
#include <Preferences.h>

#include "config.h"
#if FEATURE_BLE
#include <NimBLEDevice.h>   // after config.h: FEATURE_BLE must be known
#endif
#include "films.h"
#include "buttons.h"
#include "actions.h"
#include "exif.h"
#include "log.h"
#include "shutter.h"
#if FEATURE_SIM
#include "sim_jpeg.h"
#endif
#if FEATURE_WEB_UI
#include "html_main.h"
#endif
#include "html_ota.h"

// ============================================================
// FORWARD DECLARATIONS
// Required because Arduino IDE's auto-prototype generation fails
// for functions with default parameters defined in other .ino files.
// ============================================================

// led.ino
void blinkStep(int count, int onMs = 120, int offMs = 120);
// Boot progress blinks cost ~7 s of the ~9.5 s boot (real init is ~1 s). Off by default;
// build with -DBOOT_STEP_BLINK=1 to see which step the board got to without a serial log.
#ifndef BOOT_STEP_BLINK
#define BOOT_STEP_BLINK 0
#endif
#if BOOT_STEP_BLINK
#define BOOT_STEP(...) blinkStep(__VA_ARGS__)
#else
#define BOOT_STEP(...) ((void)0)
#endif
void blinkStatusWarning(int count = 3, int onMs = 100, int offMs = 100);
void blinkFlashFast(int count = 3, int onMs = 80, int offMs = 80);
void signalNewRollLoaded();

// persistence.ino
void loadFilmParams();
void saveFilmParams();
void resetFilmParams();
void setWifiResume();
bool takeWifiResume();
void loadAppSettings();
void saveAppSettings();
void saveDigitalSeq();
void saveRollState();
void loadRollState();

// camera.ino
bool initCamera();
bool recoverCamera();
void shutdownCamera();
int findFilmIndex(const String& id);
void applyFilmLook(const String& id);
void applyCurrentFilmLook();

// storage.ino
bool initSD();
void sdMarkDirty();
void sdSpaceLoop();
extern int sdFreeMB, sdTotalMB, lastPhotoKB;
void startRoll(const String& film);
bool developCurrentRoll(String& rollDirName, String& developedJson, String& error);
String captureAndSave();
bool photoHoldTake();
bool photoHeld();
String photoHoldSave();
void photoHoldDrop();

// wifi.ino
void wifiStart();
void wifiStop();
void wifiToggle();
void wifiStartRandom();
void wifiLoop();
void touchWifi();

// ble.ino
void blePairOpen();
void bleInit();
void bleLoop();

// controls.ino
ActionResult actionCapture();
ActionResult actionDevelop();
ActionResult actionSetFilm(const String& id);
ActionResult actionNextFilm();
ActionResult actionSetMode(bool digital);
ActionResult actionSetFlash(bool on);
ActionResult actionSetFlat(bool on);
void initControls();
void pollControls();
void prepareForRestart();

// clock.ino
ActionResult actionSetClock(const String& arg);
bool clockStamp(char* dt, char* off);

// timer.ino
ActionResult actionSetTimer(const String& arg);
ActionResult actionSetInterval(const String& arg);
void timerLoop();
void timerCancel();
bool timerActive();
int  timerSecondsLeft();
ActionResult actionFind(bool on);
bool findActive();
extern int intervalSec, intervalCount, intervalTotal;

// pro.ino
extern int proExpUs, proIso, proWb, jpegQ;
extern bool proBracket;
void proApplySensor();
void proModeChanged();
void proLoop();
void proReadExposure();
int  camAwakeXclkMhz();
void nightNoteXclk(int mhz);
ActionResult actionSetNight(const String& arg);
extern int proNight;
extern uint32_t lastExpUs;
extern uint16_t lastIso;
int  proLockStatus();
bool proLockPending();
bool proBracketActive();
ActionResult proCaptureBracket();
ActionResult actionSetExposure(const String& arg);
ActionResult actionSetIso(const String& arg);
ActionResult actionSetWb(const String& arg);
ActionResult actionSetQuality(const String& arg);
ActionResult actionSetBracket(bool on);
ActionResult actionSetLock(bool on);

// stream.ino
void camLock();
void camUnlock();
void streamBeforeCapture();
void streamAfterCapture();
bool streamRunning();
int  streamFps10();
void streamStart();
void streamStop();
extern int camWarmFrames;
void sensorWake();
extern bool cameraIdleOff;

// battery.ino
void batteryInit();
void batteryLoop();
extern int batteryPct, batteryMv;
bool batteryTooLowForWifi();
bool batteryCritical();

// burst.ino
ActionResult actionBurst(const String& arg);
extern int burstFirst, burstCount;

// power.ino
void powerNoteActivity();
void powerLoop();
int  powerState();   // 0 awake, 1 sensor still off, 2 standby (BLE still connected)

// handlers.ino
void registerRoutes();

// ============================================================
// GLOBALS
// ============================================================
WebServer server(80);
Preferences prefs;

// Hardware state
int  photoCount       = 0;   // photos in /photos (display only)
int  digitalSeq       = 0;   // highest digital_N index used
bool sdCardOK         = false;
bool cameraOK         = false;   // camera driver is running
// Photo size (OV2640 JPEG): the sensor goes up to UXGA, but the JPEG frame buffer must fit in
// memory. Boards without PSRAM keep it in DRAM and stop at SVGA; the largest size is chosen
// when the camera starts (initCamera), so changing it restarts the camera.
static const char* const PHOTO_SIZE_ID[]   = {"qvga", "vga", "svga", "xga", "sxga", "uxga"};
static const int         PHOTO_SIZE_W[]    = {320, 640, 800, 1024, 1280, 1600};
static const int         PHOTO_SIZE_COUNT  = 6;
#if !FEATURE_SIM
static const framesize_t PHOTO_FRAMESIZE[]  = {FRAMESIZE_QVGA, FRAMESIZE_VGA, FRAMESIZE_SVGA, FRAMESIZE_XGA, FRAMESIZE_SXGA, FRAMESIZE_UXGA};
#endif
int photoSizeIdx    = -1;   // the user's choice (-1 = default for this board), saved in NVS
int photoSizeActive = 1;    // what the running camera is set to
// Idle power policy (power.ino), seconds, 0 = never. Set from the app, saved in NVS.
int  idleSec = 10;   // standby (sensor off, CPU slowed, SD unmounted, BLE kept) after this long
volatile unsigned long lastActivityMs = 0;
unsigned long restartAtMs = 0;   // != 0: restart the board at this time (lets the BLE answer go out first)
bool cameraSuspendedForWifi = false;   // boards without PSRAM: the camera is stopped while the hotspot runs (see wifiStart)
bool wifiOn           = false;   // hotspot + web server running
String wifiPassNow     = "";      // password of the running hotspot

// Buttons (active LOW)
Button shutterBtn = { (uint8_t)SHUTTER_BTN_PIN, 0, false };
#if FEATURE_BTN_WIFI
Button wifiBtn    = { (uint8_t)WIFI_BTN_PIN,    0, false };
#endif
#if FEATURE_BTN_FILM
Button filmBtn    = { (uint8_t)FILM_BTN_PIN,    0, false };
#endif

// Active film presets (loaded from NVS, defaults in films.h)
FilmParams filmParams[FILM_COUNT];

// App settings (persisted in NVS)
bool   digitalMode  = false;
bool   flashEnabled = true;
bool   flatMode     = false;   // sensor delivers a neutral, low-contrast image; the phone does the look
String apSsid      = DEFAULT_AP_SSID;
String apPassword   = DEFAULT_AP_PASSWORD;

// Film roll state (persisted in NVS)
String rollFilm      = "";
String digitalFilm   = DEFAULT_FILM_ID;   // look used in digital mode (no roll), saved in NVS
bool   rollDeveloped = false;
int    rollFrames    = 0;
int    rollCount     = 0;

// ============================================================
// SETUP
// ============================================================
void setup() {
  // GPIO
  pinMode(LED_FLASH_PIN, OUTPUT);
  digitalWrite(LED_FLASH_PIN, LOW);
  pinMode(STATUS_LED_PIN, OUTPUT);
  digitalWrite(STATUS_LED_PIN, HIGH);
  BOOT_STEP(1, 250, 250);  // setup entered

#if FEATURE_SIM
  Serial.begin(115200);
#endif
  delay(100);   // LOG goes out through the ROM console: no begin() needed
  LOG.println("\n\nCharm-Cam starting...");
  otaGuardInit();
  initControls();
  BOOT_STEP(2);            // serial ready

  // Load persisted settings
  loadAppSettings();
  loadFilmParams();
  LOG.printf("Mode: %s | AP: %s\n", digitalMode ? "digital" : "analog", apSsid.c_str());

  // Wi-Fi is OFF by default (battery). It starts if requested at boot,
  // or if a restart asked for it to come back (settings change, OTA).
  LOG.println(">> STEP 1: Wi-Fi policy...");
  bool wifiResume = takeWifiResume();
  LOG.println(">> STEP 1 OK");
  BOOT_STEP(3);            // settings / Wi-Fi policy done

  // SD card first: measured on a board without PSRAM, a large camera buffer taken first
  // left too little memory to mount the card (mount_to_vfs ESP_ERR_NO_MEM).
  LOG.println(">> STEP 2: SD...");
  sdCardOK = initSD();
  LOG.println(">> STEP 2 OK");
  BOOT_STEP(4);            // SD init finished

  // Camera (takes the largest block that is left; steps down a size if it does not fit)
  LOG.println(">> STEP 3: Camera...");
  cameraOK = initCamera();
  if (!cameraOK) {
    LOG.println("WARNING: Camera init failed — continuing without camera");
  }
  loadRollState();
  applyCurrentFilmLook();  // restore film look without needing the web UI
  batteryInit();           // fuel gauge on the camera bus, if fitted
  LOG.println(">> STEP 3 OK");
  BOOT_STEP(5);            // camera init finished

  // Web server routes (registered once; the listener is started with the hotspot)
  LOG.println(">> STEP 4: Web routes...");
  registerRoutes();
  if (WIFI_START_AT_BOOT || wifiResume) wifiStart();
  LOG.println(">> STEP 4 OK");
  BOOT_STEP(6);            // routes registered

#if FEATURE_BLE
  LOG.println(">> STEP 5: BLE...");
  bleInit();
  LOG.println(">> STEP 5 OK");
#endif

  // Ready signal: 2 short red blinks (the flash LED stays dark at power-on)
  blinkStatusWarning(2, 60, 120);
  powerNoteActivity();

  LOG.println(wifiOn ? "Ready. Press shutter button to capture."
                        : "Ready. Wi-Fi is off (the app starts it).");
}

// ============================================================
// LOOP
// ============================================================
void loop() {
  if (restartAtMs && (long)(millis() - restartAtMs) >= 0) {
    prepareForRestart();
    ESP.restart();
  }
  wifiLoop();
#if FEATURE_BLE
  bleLoop();
#endif
  pollControls();
  sdSpaceLoop();
  timerLoop();
  proLoop();
  batteryLoop();
  powerLoop();
  otaGuardLoop();
}
