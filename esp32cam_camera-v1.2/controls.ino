// ============================================================
// ACTIONS — what the camera can do. Used by the physical buttons
// (below) and by the BLE command channel (ble.ino), so both give
// the same results and the same LED feedback.
// ============================================================

// Capture one frame. Analog mode needs a loaded, unfinished roll.
ActionResult actionCapture() {
  if (!digitalMode && rollFilm == "") {
    blinkStatusWarning(3, 100, 100);   // no film loaded warning
    return ACT_BLOCKED;
  }
  if (!digitalMode && (rollDeveloped || rollFrames >= ROLL_SIZE)) return ACT_BLOCKED;
  if (proBracketActive()) return proCaptureBracket();
  return captureAndSave().length() > 0 ? ACT_OK : ACT_FAIL;
}

// Develop the current roll and load a fresh one of the same film.
ActionResult actionDevelop() {
  if (digitalMode || rollFilm == "" || rollDeveloped || rollFrames == 0) return ACT_BLOCKED;
  String previousFilm = rollFilm;
  String rollDirName, developed, error;
  if (!developCurrentRoll(rollDirName, developed, error)) {
    LOG.printf("Develop failed: %s\n", error.c_str());
    return ACT_FAIL;
  }
  startRoll(previousFilm);
  LOG.printf("Developed roll, loaded new %s roll\n", previousFilm.c_str());
  return ACT_OK;
}

// Analog: load a new roll of the given film; refused while a roll is in progress
// (develop it first). Digital: there are no rolls, so this just picks the look
// the sensor uses for the next photos (saved).
// Feedback: red LED blinks N times (N = film number), then the flash LED
// lights for 1 s (new roll loaded); 3 red blinks if refused.
ActionResult actionSetFilm(const String& id) {
  int idx = findFilmIndex(id);
  if (idx < 0) return ACT_BAD;
  if (digitalMode) {
    digitalFilm = FILM_DEFAULTS[idx].id;
    saveAppSettings();
    applyCurrentFilmLook();
    LOG.printf("Digital look -> %s\n", FILM_DEFAULTS[idx].id);
    blinkStatusWarning((idx % 4) + 1, 80, 140);
    return ACT_OK;
  }
  bool rollInProgress = (rollFilm != "" && !rollDeveloped && rollFrames > 0);
  if (rollInProgress) {
    LOG.println("Film change refused: roll in progress, develop it first");
    blinkStatusWarning(3, 100, 100);
    return ACT_BLOCKED;
  }
  LOG.printf("Film -> %s\n", FILM_DEFAULTS[idx].id);
  blinkStatusWarning((idx % 4) + 1, 80, 140);   // 1-4 blinks (film number modulo 4)
  startRoll(FILM_DEFAULTS[idx].id);            // applies look + signals
  return ACT_OK;
}

ActionResult actionNextFilm() {
  int cur = findFilmIndex(digitalMode ? digitalFilm : rollFilm);   // -1 if none loaded
  return actionSetFilm(FILM_DEFAULTS[(cur + 1) % FILM_COUNT].id);
}

// Feedback (flash LED): 1 long blink = analog, 2 short blinks = digital.
ActionResult actionSetMode(bool digital) {
  if (digital == digitalMode) return ACT_OK;
  digitalMode = digital;
  proModeChanged();
  saveAppSettings();
  applyCurrentFilmLook();
  LOG.printf("Mode -> %s\n", digitalMode ? "digital" : "analog");
  if (digitalMode) blinkFlashFast(2, 120, 150);
  else             blinkFlashFast(1, 500, 0);
  return ACT_OK;
}

// Feedback: flash LED blinks = enabled, red status LED blinks = disabled.
ActionResult actionSetFlash(bool on) {
  if (on == flashEnabled) return ACT_OK;
  flashEnabled = on;
  saveAppSettings();
  LOG.printf("Flash %s\n", flashEnabled ? "enabled" : "disabled");
  if (flashEnabled) blinkFlashFast(1, 150, 0);
  else              blinkStatusWarning(1, 150, 0);
  return ACT_OK;
}

// Photo size by id ("vga"...). Measured: once BLE is running, DRAM is too fragmented to start
// the camera again at a larger size, so the choice is saved and the board restarts; the camera
// then starts first, with the whole heap. The app reconnects by itself (~8 s).
ActionResult actionSetSize(const String& id) {
  int idx = -1;
  for (int i = 0; i < PHOTO_SIZE_COUNT; i++) if (id == PHOTO_SIZE_ID[i]) idx = i;
  if (idx < 0 || idx > photoSizeMax()) return ACT_BAD;
  if (idx == photoSizeActive) { photoSizeIdx = idx; saveAppSettings(); return ACT_OK; }
  photoSizeIdx = idx;
  saveAppSettings();
  LOG.printf("Photo size -> %s (restarting to apply)\n", PHOTO_SIZE_ID[idx]);
  restartAtMs = millis() + 700;
  if (restartAtMs == 0) restartAtMs = 1;
  return ACT_OK;
}

ActionResult actionSetFlat(bool on) {
  if (on == flatMode) return ACT_OK;
  flatMode = on;
  saveAppSettings();
  applyCurrentFilmLook();
  LOG.printf("Flat mode %s\n", flatMode ? "on" : "off");
  return ACT_OK;
}

// ============================================================
// PHYSICAL CONTROLS
// ============================================================

// ---- Shutter (GPIO13): the camera's one button ----------------
//   tap                 : photo. The frame is taken the moment the button goes down and saved
//                         when it comes up, so a tap has no shutter lag.
//   hold 2 s, release   : flash on / off        (1 red tick at 2 s)
//   hold 4 s, release   : next film / look      (2 red ticks at 4 s)
//   hold 6 s (BLE)      : open the pairing window (5 fast red blinks)
//   A hold drops the frame taken at the press: no photo, no film frame used.
//   A press during the self-timer count only cancels it.
//   Developing a roll and switching analog / digital are done from the app.

static unsigned long shutDownAt  = 0;      // 0 = button up
static uint8_t       shutLevel   = 0;      // 0 tap, 1 flash, 2 film, 3 pairing (already done)
static bool          shutIgnore  = false;  // this press cancelled the self-timer

static void pollShutter(unsigned long now) {
  bool down = digitalRead(SHUTTER_BTN_PIN) == LOW;
  if (down) {
    if (shutDownAt == 0) {
      delay(SHUTTER_CONFIRM_MS);                         // a real press, not a spike
      if (digitalRead(SHUTTER_BTN_PIN) != LOW) return;
      shutDownAt = now ? now : 1;
      shutLevel = 0;
      shutIgnore = timerActive();
      if (shutIgnore) { timerCancel(); return; }
      powerNoteActivity();                               // out of standby: CPU clock, card
      LOG.println("Shutter down");
      photoHoldTake();                                   // false: the release falls back to actionCapture
      return;
    }
    if (shutIgnore) return;
    unsigned long held = now - shutDownAt;
    uint8_t lvl = held >= HOLD_FILM_MS ? 2 : held >= HOLD_FLASH_MS ? 1 : 0;
#if FEATURE_BLE
    if (held >= BLE_PAIR_HOLD_MS) lvl = 3;
#endif
    if (lvl > shutLevel) {
      shutLevel = lvl;
      if (lvl == 1) { photoHoldDrop(); blinkStatusWarning(1, 40, 0); }
      else if (lvl == 2) blinkStatusWarning(2, 40, 120);
#if FEATURE_BLE
      else if (lvl == 3) blePairOpen();
#endif
    }
    return;
  }

  if (shutDownAt == 0) return;
  shutDownAt = 0;
  if (shutIgnore) return;
  powerNoteActivity();
  switch (shutLevel) {
    case 0:
      LOG.println("Shutter pressed!");
      if (photoHeld()) photoHoldSave();
      else actionCapture();
      break;
    case 1: actionSetFlash(!flashEnabled); break;
    case 2: actionNextFilm(); break;
    default: break;
  }
  photoHoldDrop();
}

// ---- Film / mode button (GPIO12) -----------------------------
//   short : next film (see actionSetFilm for the rules)
//   long  : toggle analog / digital

#if FEATURE_BTN_FILM
static void filmShort() { actionNextFilm(); }
static void filmLong()  { actionSetMode(!digitalMode); }
#endif

// ---- Wi-Fi button (GPIO3) ------------------------------------
//   short           : hotspot on / off  (2 short red blinks = on, 1 long = off)
//   hold 2 s, release: flash on / off   (a quick red tick marks the 2 s point)
//   hold 6 s (BLE)  : open the BLE pairing window (5 fast red blinks)

#if FEATURE_BTN_WIFI
static void wifiBtnShort() { wifiToggle(); }
static void wifiBtnLong()  { actionSetFlash(!flashEnabled); }

static void pollWifiButton(unsigned long now) {
#if FEATURE_BLE
  const unsigned long vlong = BLE_PAIR_HOLD_MS;
#else
  const unsigned long vlong = 0;
#endif
  ButtonEvent e = pollButton(wifiBtn, now, vlong);
  if (e == BTN_SHORT)      wifiBtnShort();
  else if (e == BTN_LONG)  wifiBtnLong();
#if FEATURE_BLE
  else if (e == BTN_VLONG) blePairOpen();
#endif

  // Cue when the hold reaches the "long" threshold: release now for flash,
  // keep holding for BLE pairing.
#if FEATURE_BLE
  static bool cueGiven = false;
  if (wifiBtn.downAt == 0) {
    cueGiven = false;
  } else if (!cueGiven && now - wifiBtn.downAt >= LONG_PRESS_MS) {
    cueGiven = true;
    blinkStatusWarning(1, 40, 0);
  }
#endif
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

  pollShutter(now);
  ButtonEvent e;

#if FEATURE_BTN_FILM
  e = pollButton(filmBtn, now);
  if (e == BTN_SHORT)     filmShort();
  else if (e == BTN_LONG) filmLong();
#endif

#if FEATURE_BTN_WIFI
  pollWifiButton(now);
#endif
}

// Release the strapping-pin pull-up before a software restart so the
// bootloader never samples GPIO12 high.
void prepareForRestart() {
  otaBeforeRestart();
  shutdownCamera();
  if (wifiOn) setWifiResume();   // bring the hotspot back after the reboot
#if FEATURE_BTN_FILM
  pinMode(FILM_BTN_PIN, INPUT);
#endif
}
