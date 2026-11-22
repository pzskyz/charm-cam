// ============================================================
// PHYSICAL CONTROLS — shutter button and film/mode button
// ============================================================

// ---- Shutter (GPIO13) ----------------------------------------
//   short : capture
//   long  : analog  -> develop roll and reload same film
//                      (or load a random film if none is loaded)
//           digital -> capture (a long press still takes a photo)

static void shutterShort() {
  Serial.println("Shutter pressed!");
  if (!digitalMode && rollFilm == "") {
    blinkStatusWarning(3, 100, 100);   // no film loaded warning
  } else {
    captureAndSave();
  }
}

static void shutterLong() {
  if (digitalMode) { shutterShort(); return; }

  Serial.println("Long press detected!");
  if (rollFilm == "") {
    // No roll loaded — load a random one
    String pick = FILM_DEFAULTS[esp_random() % FILM_COUNT].id;
    startRoll(pick);
    Serial.printf("Long press: no roll loaded, started random %s roll\n", pick.c_str());
  } else if (!rollDeveloped && rollFrames > 0) {
    String previousFilm = rollFilm;
    String rollDirName, developed, error;
    if (developCurrentRoll(rollDirName, developed, error)) {
      startRoll(previousFilm);
      Serial.printf("Long press: developed roll, loaded new %s roll\n", previousFilm.c_str());
    } else {
      Serial.printf("Long press develop failed: %s\n", error.c_str());
      blinkStatusWarning(3, 100, 100);
    }
  } else {
    // Nothing to develop — warn with LED
    blinkStatusWarning(3, 100, 100);
  }
}

// ---- Film / mode button (GPIO12) -----------------------------
//   short : next film. Blocked in digital mode and while a roll is in
//           progress (develop it first) -> 3 red blinks.
//           On success: red LED blinks N times (N = film number),
//           then the flash LED lights for 1 s (new roll loaded).
//   long  : toggle analog / digital.
//           flash LED: 1 long blink = analog, 2 short blinks = digital.

#if FEATURE_BTN_FILM

static void filmShort() {
  bool rollInProgress = (rollFilm != "" && !rollDeveloped && rollFrames > 0);
  if (digitalMode || rollInProgress) {
    Serial.println(digitalMode ? "Film button: ignored in digital mode"
                               : "Film button: roll in progress, develop it first");
    blinkStatusWarning(3, 100, 100);
    return;
  }
  int cur  = findFilmIndex(rollFilm);          // -1 if none loaded
  int next = (cur + 1) % FILM_COUNT;
  Serial.printf("Film button: -> %s\n", FILM_DEFAULTS[next].id);
  blinkStatusWarning(next + 1, 80, 140);
  startRoll(FILM_DEFAULTS[next].id);           // applies look + signals
}

static void filmLong() {
  digitalMode = !digitalMode;
  saveAppSettings();
  applyCurrentFilmLook();
  Serial.printf("Film button: mode -> %s\n", digitalMode ? "digital" : "analog");
  if (digitalMode) blinkFlashFast(2, 120, 150);
  else             blinkFlashFast(1, 500, 0);
}

#endif

// ---- Wi-Fi button (GPIO3) ------------------------------------
//   short : hotspot on / off  (status LED: 2 short blinks = on, 1 long = off)
//   long  : flash on / off    (flash LED blinks = enabled,
//                              red status LED blinks = disabled)

#if FEATURE_BTN_WIFI

static void wifiBtnShort() {
  wifiToggle();
}

static void wifiBtnLong() {
  flashEnabled = !flashEnabled;
  saveAppSettings();
  Serial.printf("Flash %s\n", flashEnabled ? "enabled" : "disabled");
  if (flashEnabled) blinkFlashFast(1, 150, 0);
  else              blinkStatusWarning(1, 150, 0);
}

#endif

// ---- Polling -------------------------------------------------

void initControls() {
  pinMode(SHUTTER_BTN_PIN, INPUT_PULLUP);
#if FEATURE_BTN_WIFI
  pinMode(WIFI_BTN_PIN, INPUT_PULLUP);
#endif
#if FEATURE_BTN_FILM
  // Only now (after boot) enable the pull-up on the strapping pin
  pinMode(FILM_BTN_PIN, INPUT_PULLUP);
#endif
}

void pollControls() {
  unsigned long now = millis();

  ButtonEvent e = pollButton(shutterBtn, now);
  if (e == BTN_SHORT)     shutterShort();
  else if (e == BTN_LONG) shutterLong();

#if FEATURE_BTN_FILM
  e = pollButton(filmBtn, now);
  if (e == BTN_SHORT)     filmShort();
  else if (e == BTN_LONG) filmLong();
#endif

#if FEATURE_BTN_WIFI
  e = pollButton(wifiBtn, now);
  if (e == BTN_SHORT)     wifiBtnShort();
  else if (e == BTN_LONG) wifiBtnLong();
#endif
}

// Release the strapping-pin pull-up before a software restart so the
// bootloader never samples GPIO12 high.
void prepareForRestart() {
  if (wifiOn) setWifiResume();   // bring the hotspot back after the reboot
#if FEATURE_BTN_FILM
  pinMode(FILM_BTN_PIN, INPUT);
#endif
}
