// ============================================================
// SELF-TIMER and INTERVAL (timelapse) — counted on the camera, so the phone may sleep
// ============================================================
// BLE `timer:<s>`        2..60 s, then one photo; `timer:0` cancels. The red LED blinks once a
//                        second, fast for the last 2 s. A shutter press during the count cancels it.
// BLE `interval:<s>,<n>` one photo every s seconds (5..3600), n photos (1..9999, 0 = until stopped);
//                        `interval:0` stops. The first photo is taken s seconds after the command.
//                        Between photos the camera may go to standby as usual; each shot wakes it.
//                        Stops by itself when a photo fails (roll full, SD card full, no card).
// Status: `tmr` self-timer seconds left (0 = none), `iv` interval seconds (0 = off),
//         `ivc` photos taken in this run, `ivn` planned (0 = until stopped).

static unsigned long timerFireAt = 0;      // 0 = no self-timer
static unsigned long timerLedAt = 0;
static bool          timerLedOn = false;
int           intervalSec = 0, intervalCount = 0, intervalTotal = 0;
static unsigned long intervalNextAt = 0;

bool timerActive() { return timerFireAt != 0; }

int timerSecondsLeft() {
  if (!timerFireAt) return 0;
  long ms = (long)(timerFireAt - millis());
  return ms <= 0 ? 0 : (int)((ms + 999) / 1000);
}

static void timerLed(bool on) {
  timerLedOn = on;
  digitalWrite(STATUS_LED_PIN, on ? LOW : HIGH);   // active LOW
}

void timerCancel() {
  if (!timerFireAt) return;
  timerFireAt = 0;
  timerLed(false);
  LOG.println("Self-timer cancelled");
}

static bool digitsOnly(const String& s, size_t maxLen) {
  if (s.length() == 0 || s.length() > maxLen) return false;
  for (size_t i = 0; i < s.length(); i++) if (s[i] < '0' || s[i] > '9') return false;
  return true;
}

ActionResult actionSetTimer(const String& arg) {
  if (!digitsOnly(arg, 3)) return ACT_BAD;
  int s = arg.toInt();
  if (s == 0) { timerCancel(); return ACT_OK; }
  if (s < 2 || s > 60) return ACT_BAD;
  if (!digitalMode && (rollFilm == "" || rollDeveloped || rollFrames >= ROLL_SIZE)) return ACT_BLOCKED;
  timerFireAt = millis() + (unsigned long)s * 1000UL;
  if (timerFireAt == 0) timerFireAt = 1;
  timerLedAt = 0;
  LOG.printf("Self-timer: %d s\n", s);
  return ACT_OK;
}

ActionResult actionSetInterval(const String& arg) {
  if (arg == "0") {
    if (intervalSec) LOG.printf("Interval stopped after %d photo(s)\n", intervalCount);
    intervalSec = 0;
    return ACT_OK;
  }
  int comma = arg.indexOf(',');
  if (comma < 0) return ACT_BAD;
  String a = arg.substring(0, comma), b = arg.substring(comma + 1);
  if (!digitsOnly(a, 4) || !digitsOnly(b, 4)) return ACT_BAD;
  int s = a.toInt(), n = b.toInt();
  if (s < 5 || s > 3600) return ACT_BAD;
  if (!digitalMode && (rollFilm == "" || rollDeveloped || rollFrames >= ROLL_SIZE)) return ACT_BLOCKED;
  intervalSec = s;
  intervalTotal = n;
  intervalCount = 0;
  intervalNextAt = millis() + (unsigned long)s * 1000UL;
  LOG.printf("Interval: every %d s, %d photo(s) (0 = until stopped)\n", s, n);
  return ACT_OK;
}

// ---- "find my camera" (BLE `find`): 8 s of short flash pulses and a fast red blink ----
static unsigned long findUntil = 0, findStepAt = 0;
static uint8_t findStep = 0;

bool findActive() { return findUntil != 0; }

ActionResult actionFind(bool on) {
  if (!on) {
    findUntil = 0;
    digitalWrite(LED_FLASH_PIN, LOW);
    digitalWrite(STATUS_LED_PIN, HIGH);
    return ACT_OK;
  }
  findUntil = millis() + 8000UL;
  if (findUntil == 0) findUntil = 1;
  findStepAt = 0;
  findStep = 0;
  LOG.println("Find: blinking");
  return ACT_OK;
}

static void findLoop(unsigned long now) {
  if (!findUntil) return;
  if ((long)(now - findUntil) >= 0) { actionFind(false); return; }
  if ((long)(now - findStepAt) < 0) return;
  // Two 30 ms flash pulses, then a pause: visible across a room, not blinding, little battery.
  static const uint16_t pattern[] = {30, 120, 30, 520};
  bool lit = (findStep % 2) == 0;
  digitalWrite(LED_FLASH_PIN, lit ? HIGH : LOW);
  digitalWrite(STATUS_LED_PIN, (findStep / 2) % 2 ? HIGH : LOW);
  findStepAt = now + pattern[findStep % 4];
  findStep++;
}

// Called every loop().
void timerLoop() {
  unsigned long now = millis();
  findLoop(now);
  if (timerFireAt) {
    long left = (long)(timerFireAt - now);
    if (left <= 0) {
      timerFireAt = 0;
      timerLed(false);
      powerNoteActivity();                 // out of standby, card mounted
      ActionResult r = actionCapture();
      LOG.printf("Self-timer: %s\n", actionResultName(r));
    } else if ((long)(now - timerLedAt) >= 0) {
      // Slow blink (100 ms each second), fast for the last 2 s.
      bool fast = left <= 2000;
      timerLed(!timerLedOn);
      timerLedAt = now + (timerLedOn ? 100 : (fast ? 150 : 900));
    }
  }
  if (intervalSec && (long)(now - intervalNextAt) >= 0) {
    intervalNextAt += (unsigned long)intervalSec * 1000UL;
    if ((long)(now - intervalNextAt) >= 0) intervalNextAt = now + (unsigned long)intervalSec * 1000UL;   // fell behind: no burst
    powerNoteActivity();
    ActionResult r = actionCapture();
    if (r != ACT_OK) {
      LOG.printf("Interval stopped: photo %s\n", actionResultName(r));
      intervalSec = 0;
    } else if (++intervalCount >= intervalTotal && intervalTotal > 0) {
      LOG.printf("Interval done: %d photo(s)\n", intervalCount);
      intervalSec = 0;
    }
  }
}
