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
 *   camera.ino       — OV2640 camera init, film look
 *   storage.ino      — SD card, file ops, roll logic, capture
 *   handlers.ino     — HTTP request handlers & route registration
 */

#include "esp_camera.h"
#include "Arduino.h"
#include "FS.h"
#include "SD_MMC.h"
#include "WiFi.h"
#include "WebServer.h"
#include <DNSServer.h>
#include <ESPmDNS.h>
#include <Preferences.h>
#include <Update.h>

#include "config.h"
#include "films.h"
#include "buttons.h"
#include "html_main.h"
#include "html_ota.h"

// ============================================================
// FORWARD DECLARATIONS
// Required because Arduino IDE's auto-prototype generation fails
// for functions with default parameters defined in other .ino files.
// ============================================================

// led.ino
void blinkStep(int count, int onMs = 120, int offMs = 120);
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
void saveRollState();
void loadRollState();

// camera.ino
bool initCamera();
int findFilmIndex(const String& id);
void applyFilmLook(const String& id);
void applyCurrentFilmLook();

// storage.ino
bool initSD();
void startRoll(const String& film);
bool developCurrentRoll(String& rollDirName, String& developedJson, String& error);
String captureAndSave();

// wifi.ino
void wifiStart();
void wifiStop();
void wifiToggle();
void wifiLoop();
void touchWifi();

// controls.ino
void initControls();
void pollControls();
void prepareForRestart();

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
bool wifiOn           = false;   // hotspot + web server running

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
String apSsid      = DEFAULT_AP_SSID;
String apPassword   = DEFAULT_AP_PASSWORD;

// Film roll state (persisted in NVS)
String rollFilm      = "";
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
  blinkStep(1, 250, 250);  // setup entered

  Serial.begin(115200);
  delay(500);
  Serial.println("\n\nCharm-Cam starting...");
  // After Serial.begin(): the Wi-Fi button shares GPIO3 with UART0 RX, so its
  // pull-up must be (re)configured once the UART has claimed the pin.
  initControls();
  blinkStep(2);            // serial ready

  // Load persisted settings
  loadAppSettings();
  loadFilmParams();
  Serial.printf("Mode: %s | AP: %s\n", digitalMode ? "digital" : "analog", apSsid.c_str());

  // Wi-Fi is OFF by default (battery). It starts if requested at boot,
  // or if a restart asked for it to come back (settings change, OTA).
  Serial.println(">> STEP 1: Wi-Fi policy...");
  bool wifiResume = takeWifiResume();
  Serial.println(">> STEP 1 OK");
  blinkStep(3);            // settings / Wi-Fi policy done

  // Camera
  Serial.println(">> STEP 2: Camera...");
  if (!initCamera()) {
    Serial.println("WARNING: Camera init failed — continuing without camera");
  }
  Serial.println(">> STEP 2 OK");
  blinkStep(4);            // camera init finished

  // SD card
  Serial.println(">> STEP 3: SD...");
  sdCardOK = initSD();
  loadRollState();
  applyCurrentFilmLook();  // restore film look without needing the web UI
  Serial.println(">> STEP 3 OK");
  blinkStep(5);            // SD init finished

  // Web server routes (registered once; the listener is started with the hotspot)
  Serial.println(">> STEP 4: Web routes...");
  registerRoutes();
  if (WIFI_START_AT_BOOT || wifiResume) wifiStart();
  Serial.println(">> STEP 4 OK");
  blinkStep(6);            // routes registered

  // Ready signal — 3x flash blink
  blinkFlashFast(3, 80, 80);

  Serial.println(wifiOn ? "Ready. Press shutter button to capture."
                        : "Ready. Wi-Fi is off — press the Wi-Fi button to start the hotspot.");
}

// ============================================================
// LOOP
// ============================================================
void loop() {
  wifiLoop();
  pollControls();
}
