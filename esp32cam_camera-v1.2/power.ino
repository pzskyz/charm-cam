// ============================================================
// POWER — idle policy: one timeout, then standby with the BLE link kept
// ============================================================
// The timeout is set from the phone app (BLE `idle:<s>`, 0 = never) and saved.
// Standby: the OV2640 is powered down through PWDN, the CPU drops to STANDBY_CPU_MHZ, the main
// loop paces itself, the SD card is unmounted (boards with PSRAM; see parkSd) and the phone is
// asked for a slow BLE connection (long interval + peripheral latency). The BLE link STAYS UP:
// any command from the app, a new connection or a button wakes the board at once (no reboot).
// The sensor itself starts again with the next shot (~0.4 s, a few frames dropped for exposure).
// There is no deep sleep: it turns the radio off, which is no better than the power switch (this
// board has no 32 kHz crystal, so the ESP32 cannot keep a BLE link through light sleep either).
// Awake, the loop still yields 1 ms per pass so the idle task can halt the CPU between polls.
// Nothing goes idle while the hotspot is on, a BLE transfer runs, the pairing window is open, or a
// button is held. Any button, BLE command, BLE connection or photo restarts the idle clock.
// Measured (5 V in, before these changes): awake 0.7 W, sensor off at 240 MHz 0.44 W, standby 0.24 W.

static bool          standbyNow  = false;
static uint32_t      awakeCpuMhz = 0;      // the CPU clock before standby, restored on wake
static bool          sdParked    = false;  // unmounted by standby, to be mounted again on wake
static unsigned long sdRetryAt   = 0;

#if FEATURE_BLE
void bleSetLowPower(bool low);   // ble.ino
#endif
bool sdMount();                  // storage.ino

// The card is only unmounted on boards with PSRAM: without it the camera's frame buffer sits in
// DRAM, and mounting after the camera has started can fail for lack of memory (see setup()).
static void parkSd() {
#if !FEATURE_SIM
  if (!sdCardOK || !psramFound()) return;
  SD_MMC.end();
  sdCardOK = false;
  sdParked = true;
#endif
}

static void unparkSd() {
  if (!sdParked) return;
  sdCardOK = sdMount();
  if (sdCardOK) { sdParked = false; return; }
  LOG.println("Standby: SD card did not mount again, retrying");
  sdRetryAt = millis() + 3000;
}

static void exitStandby() {
  if (!standbyNow) return;
  standbyNow = false;
#if !FEATURE_SIM
  if (awakeCpuMhz) setCpuFrequencyMhz(awakeCpuMhz);
#endif
#if FEATURE_BLE
  bleSetLowPower(false);
#endif
  unparkSd();
  LOG.println("Standby: awake");
}

static void enterStandby() {
  if (standbyNow) return;
  if (cameraOK && !cameraIdleOff) sensorStandby();
  parkSd();
#if !FEATURE_SIM
  awakeCpuMhz = getCpuFrequencyMhz();
  if (awakeCpuMhz > STANDBY_CPU_MHZ) setCpuFrequencyMhz(STANDBY_CPU_MHZ);
#endif
#if FEATURE_BLE
  bleSetLowPower(true);
#endif
  standbyNow = true;
  LOG.printf("Idle %d s: standby (BLE stays connected)\n", idleSec);
}

// Main loop only (it may change the CPU clock and mount the card).
void powerNoteActivity() {
  lastActivityMs = millis();
  exitStandby();
}

// 0 awake, 1 awake but the sensor is still off (starts with the next shot), 2 standby.
int powerState() { return standbyNow ? 2 : cameraIdleOff ? 1 : 0; }

static bool xferRunning() {
#if FEATURE_BLE
  return xf.active;
#else
  return false;
#endif
}

static bool powerBusy() {
  if (wifiOn || timerActive() || findActive() || proLockPending()) return true;   // blinking needs the loop on time
#if FEATURE_BLE
  if (pairingWindowOpen() || xf.active) return true;
#endif
  return false;
}

// Level of every button pin: any pressed counts as activity (and wakes the sensor early).
static bool anyButtonDown() {
  if (digitalRead(SHUTTER_BTN_PIN) == LOW) return true;
#if FEATURE_BTN_FILM
  if (digitalRead(FILM_BTN_PIN) == LOW) return true;
#endif
#if FEATURE_BTN_WIFI
  if (digitalRead(WIFI_BTN_PIN) == LOW) return true;
#endif
  return false;
}

void powerLoop() {
  if (anyButtonDown()) {
    powerNoteActivity();
    if (cameraIdleOff) recoverCamera();   // start the sensor while the button is still going down
  }
  if (sdParked && !standbyNow && (long)(millis() - sdRetryAt) >= 0) unparkSd();

  if (powerBusy()) {
    powerNoteActivity();
    // Transfers and the web server want every cycle; the pairing window does not need them.
    if (!wifiOn && !xferRunning()) delay(1);
    return;
  }

  // lastActivityMs is also set by the BLE host task (new connection): read it once.
  unsigned long idle = millis() - lastActivityMs;
  int limit = idleSec;
  if (batteryCritical() && (limit == 0 || limit > 5)) limit = 5;   // battery.ino: save what is left
  bool due = limit > 0 && idle >= (unsigned long)limit * 1000UL;
  if (standbyNow && !due) exitStandby();
  if (due) enterStandby();
  // Let the idle task halt the CPU instead of spinning: 20 ms in standby still catches every
  // button press, 1 ms awake keeps BLE commands and buttons as quick as before.
  delay(standbyNow ? STANDBY_LOOP_DELAY_MS : 1);
}

// Seconds, 0 = never, capped at an hour.
ActionResult actionSetIdle(int sec) {
  if (sec < 0 || sec > 3600) return ACT_BAD;
  idleSec = sec;
  saveAppSettings();
  powerNoteActivity();
  LOG.printf("Standby after %d s idle\n", sec);
  return ACT_OK;
}
