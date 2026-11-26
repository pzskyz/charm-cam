// ============================================================
// PRO MODE — manual sensor controls (digital mode only), and the JPEG quality (all modes)
// ============================================================
// BLE commands (docs/ble-protocol.md):
//   exp:<us>   shutter time in microseconds, 0 = auto exposure. The OV2640 counts exposure in sensor
//              lines; EXP_LINE_US (config.h) converts, so the times are approximate.
//   iso:<n>    100..3200 (sensor gain 1x..31x), 0 = auto gain
//   wb:film    white balance from the film preset; wb:<0..4> auto, sunny, cloudy, office, home
//   lock:1|0   AE/AWB lock: freezes the automatic exposure, gain and white balance as they are now
//              (after the sensor has settled), for a series that should not drift. Not saved.
//   bkt:1|0    bracketing: every shot becomes 3 photos (normal, darker, brighter)
//   q:0|1|2    JPEG quality fine / normal / basic (smaller files)
//   night:0|1|2  night mode: the sensor runs slower so one frame (and so the longest exposure) lasts
//              longer. 1: sensor clock NIGHT_XCLK_MHZ (4x, auto exposure up to ~1/4 s), the clock the
//              idle policy already uses. 2: also the sensor's own clock divider halved again (8x,
//              ~1/2 s; experimental). Live view and the time to take a photo slow down the same way.
// In analog mode only the film preset counts: everything automatic, nothing locked.
// Status: ex, iso, wb (-1 = film), lck (0 off, 1 settling, 2 locked), bkt, q, nt.

int  proExpUs   = 0;
int  proIso     = 0;
int  proWb      = -1;
bool proBracket = false;
int  jpegQ      = 0;
int  proNight   = 0;
static int nightXclkNow = 0;      // sensor clock (MHz) set here while awake, 0 = not yet
static int clkrcBase = -1, clkrcWritten = -1;   // CLKRC before night 2, and what night 2 wrote

static int nightLevel() { return digitalMode ? proNight : 0; }

// Sensor clock while awake: the normal one, or the slow night one.
int camAwakeXclkMhz() {
#if FEATURE_SIM
  return 20;
#else
  return nightLevel() > 0 ? NIGHT_XCLK_MHZ : xclkHz / 1000000;
#endif
}
void nightNoteXclk(int mhz) { nightXclkNow = mhz; }

// How long one exposure line is now (µs): EXP_LINE_US at 20 MHz, longer with a slower clock.
static long camLineUs() {
  int mhz = camAwakeXclkMhz();
  long us = (long)EXP_LINE_US * 20L / (mhz > 0 ? mhz : 20);
  if (nightLevel() == 2) us *= 2;
  return us;
}
static uint8_t       proLockState = 0;   // 0 off, 1 waiting for the sensor to settle, 2 locked
static unsigned long proLockAt    = 0;

static const int JPEG_Q_VALUE[3] = {6, 10, 16};   // OV2640 quality register: lower = better, bigger

static bool proDigits(const String& s, size_t maxLen) {
  if (s.length() == 0 || s.length() > maxLen) return false;
  for (size_t i = 0; i < s.length(); i++) if (s[i] < '0' || s[i] > '9') return false;
  return true;
}

int proLockStatus() { return proLockState; }
bool proLockPending() { return proLockState == 1; }

#if !FEATURE_SIM
// Exposure in sensor lines for a shutter time. A slower sensor clock (the 10 MHz fallback) makes
// every line longer.
static int proExpLines(long us) {
  long lineUs = camLineUs();
  long lines = (us + lineUs / 2) / lineUs;
  if (lines < 1) lines = 1;
  if (lines > 1200) lines = 1200;
  return (int)lines;
}

// Gain table index of the driver (0..30, about 1x..31x) for an ISO number; ISO 100 = 1x.
static int proGainIdx(int iso) {
  int idx = (iso + 50) / 100 - 1;
  if (idx < 0) idx = 0;
  if (idx > 30) idx = 30;
  return idx;
}

// Night mode clocks. Not while the sensor idles (sensorWake() puts the awake clock back).
// CLKRC (sensor bank 0x11): bits 5..0 divide the clock by (n + 1). The driver rewrites it on every
// frame size change, so night 2 checks whether its own value is still there.
static void nightApplyClock(sensor_t* s) {
  if (cameraIdleOff) return;
  int mhz = camAwakeXclkMhz();
  if (mhz != nightXclkNow) {
    s->set_xclk(s, LEDC_TIMER_0, mhz);
    nightXclkNow = mhz;
    camWarmFrames += 3;
  }
  if (!s->get_reg || !s->set_reg) return;
  int cur = s->get_reg(s, 0x111, 0xFF);
  if (cur < 0) return;
  if (nightLevel() == 2) {
    if (cur != clkrcWritten) {
      clkrcBase = cur;
      int div = ((cur & 0x3F) + 1) * 2 - 1;
      if (div > 0x3F) div = 0x3F;
      clkrcWritten = (cur & 0xC0) | div;
      s->set_reg(s, 0x111, 0xFF, clkrcWritten);
      camWarmFrames += 3;
      LOG.printf("Night: CLKRC 0x%02x -> 0x%02x\n", cur, clkrcWritten);
    }
  } else if (clkrcWritten >= 0) {
    if (cur == clkrcWritten && clkrcBase >= 0) s->set_reg(s, 0x111, 0xFF, clkrcBase);
    clkrcWritten = -1;
    camWarmFrames += 3;
  }
}

static void proApplyLock(sensor_t* s) {
  s->set_exposure_ctrl(s, 0);   // the AEC / AGC / AWB stop and keep their last values
  s->set_gain_ctrl(s, 0);
  s->set_whitebal(s, 0);
}
#endif

// Called at the end of applyFilmLook(), after the film's own settings went in.
void proApplySensor() {
#if !FEATURE_SIM
  sensor_t* s = esp_camera_sensor_get();
  if (!s) return;
  int q = JPEG_Q_VALUE[jpegQ];
  if (!psramFound() && q < 10) q = 10;   // the DRAM frame buffer was sized for quality 10
  s->set_quality(s, q);
  nightApplyClock(s);
  if (!digitalMode) {
    s->set_exposure_ctrl(s, 1);
    s->set_gain_ctrl(s, 1);
    return;
  }
  if (proWb >= 0) s->set_wb_mode(s, proWb);
  if (proExpUs) { s->set_exposure_ctrl(s, 0); s->set_aec_value(s, proExpLines(proExpUs)); }
  else            s->set_exposure_ctrl(s, 1);
  if (proIso)   { s->set_gain_ctrl(s, 0); s->set_agc_gain(s, proGainIdx(proIso)); }
  else            s->set_gain_ctrl(s, 1);
  if (proLockState == 2) proApplyLock(s);
#endif
}

static void proReapply() { applyCurrentFilmLook(); }

ActionResult actionSetExposure(const String& arg) {
  if (!proDigits(arg, 7)) return ACT_BAD;
  long us = arg.toInt();
  if (us != 0 && (us < 50 || us > 1000000)) return ACT_BAD;
  proExpUs = (int)us;
  proLockState = 0;
  saveAppSettings();
  proReapply();
  LOG.printf("Pro: exposure %s%ld us\n", us ? "" : "auto ", us);
  return ACT_OK;
}

ActionResult actionSetIso(const String& arg) {
  if (!proDigits(arg, 4)) return ACT_BAD;
  int iso = arg.toInt();
  if (iso != 0 && (iso < 100 || iso > 3200)) return ACT_BAD;
  proIso = iso;
  proLockState = 0;
  saveAppSettings();
  proReapply();
  LOG.printf("Pro: ISO %d (0 = auto)\n", iso);
  return ACT_OK;
}

ActionResult actionSetWb(const String& arg) {
  int wb;
  if (arg == "film") wb = -1;
  else if (arg.length() == 1 && arg[0] >= '0' && arg[0] <= '4') wb = arg[0] - '0';
  else return ACT_BAD;
  proWb = wb;
  proLockState = 0;
  saveAppSettings();
  proReapply();
  LOG.printf("Pro: white balance %d (-1 = film)\n", wb);
  return ACT_OK;
}

ActionResult actionSetQuality(const String& arg) {
  if (arg.length() != 1 || arg[0] < '0' || arg[0] > '2') return ACT_BAD;
  jpegQ = arg[0] - '0';
  saveAppSettings();
  proReapply();
  return ACT_OK;
}

ActionResult actionSetNight(const String& arg) {
  if (arg.length() != 1 || arg[0] < '0' || arg[0] > '2') return ACT_BAD;
  int n = arg[0] - '0';
  if (n > 0 && !digitalMode) return ACT_BLOCKED;
  camLock();   // the live view must not grab a frame while the clock changes
  proNight = n;
  proLockState = 0;
  if (cameraIdleOff) sensorWake();
  saveAppSettings();
  proReapply();
  camUnlock();
  LOG.printf("Night mode %d\n", n);
  return ACT_OK;
}

ActionResult actionSetBracket(bool on) {
  if (!digitalMode && on) return ACT_BLOCKED;
  proBracket = on;
  saveAppSettings();
  return ACT_OK;
}

// The lock has to wait until the sensor runs at its normal clock and auto exposure has settled:
// in standby the clock is slow, and an exposure frozen then would be 4x off after waking.
ActionResult actionSetLock(bool on) {
  if (!on) {
    if (proLockState) { proLockState = 0; proReapply(); }
    return ACT_OK;
  }
  if (!digitalMode) return ACT_BLOCKED;
  if (proLockState) return ACT_OK;
#if !FEATURE_SIM
  if (!recoverCamera()) return ACT_FAIL;   // also wakes the sensor
#endif
  proLockState = 1;
  proLockAt = millis() + PRO_LOCK_SETTLE_MS;
  return ACT_OK;
}

// Mode change: the lock and bracketing only exist in digital mode.
void proModeChanged() {
  if (!digitalMode) { proLockState = 0; proBracket = false; }
}

void proLoop() {
  if (proLockState != 1) return;
  if (cameraIdleOff) { proLockAt = millis() + PRO_LOCK_SETTLE_MS; recoverCamera(); return; }
  if ((long)(millis() - proLockAt) < 0) return;
#if !FEATURE_SIM
  // Keep the sensor streaming while settling: the driver only updates exposure on live frames.
  camLock();
  camera_fb_t* fb = esp_camera_fb_get();
  if (fb) esp_camera_fb_return(fb);
  sensor_t* s = esp_camera_sensor_get();
  if (s) proApplyLock(s);
  camUnlock();
#endif
  proLockState = 2;
  LOG.println("Pro: exposure / white balance locked");
}

// ---- What the sensor actually used (item 12): read back after each shot ----
// OV2640 sensor bank (get_reg bank bit 0x100): AEC[15:10] = REG45[5:0], AEC[9:2] = REG10, AEC[1:0] =
// REG04[1:0], in lines; GAIN = REG00: (b7+1)(b6+1)(b5+1)(b4+1)(1 + b3..0 / 16). ISO 100 = 1x, as
// in iso:<n>. Times use EXP_LINE_US like exp:<us>, so they are as approximate as those.
uint32_t lastExpUs = 0;   // 0 = not known (simulator, read failed)
uint16_t lastIso   = 0;

void proReadExposure() {
  lastExpUs = 0;
  lastIso = 0;
#if !FEATURE_SIM
  sensor_t* s = esp_camera_sensor_get();
  if (!s || !s->get_reg) return;
  int r45 = s->get_reg(s, 0x145, 0xFF), r10 = s->get_reg(s, 0x110, 0xFF), r04 = s->get_reg(s, 0x104, 0xFF);
  int g = s->get_reg(s, 0x100, 0xFF);
  if (r45 < 0 || r10 < 0 || r04 < 0 || g < 0) return;
  long lines = ((long)(r45 & 0x3F) << 10) | ((long)r10 << 2) | (r04 & 0x03);
  lastExpUs = (uint32_t)(lines * camLineUs());
  // gain x16, then ISO = gain x 100
  long gain16 = (16 + (g & 0x0F));
  for (int b = 4; b < 8; b++) if (g & (1 << b)) gain16 *= 2;
  long iso = (gain16 * 100 + 8) / 16;
  lastIso = (uint16_t)(iso > 65535 ? 65535 : iso);
  LOG.printf("Exposure: %ld lines (~%lu us), gain reg 0x%02x (ISO ~%u)\n", lines, (unsigned long)lastExpUs, g, lastIso);
#endif
}

// One shutter press with bracketing on: normal, one stop darker, one stop brighter. Manual shutter:
// half / double the time. Auto: exposure compensation -2 / +2, with time for the AE to follow. A
// locked exposure cannot be stepped, so then it is a single photo.
bool proBracketActive() { return digitalMode && proBracket && !(proLockState == 2 && !proExpUs); }

ActionResult proCaptureBracket() {
  int ok = 0;
  int filmAe = filmParams[max(0, findFilmIndex(digitalFilm))].ae;
  for (int step = 0; step < 3; step++) {
    int dir = step == 0 ? 0 : step == 1 ? -1 : 1;
#if !FEATURE_SIM
    sensor_t* s = esp_camera_sensor_get();
    if (s && dir != 0) {
      if (proExpUs) {
        long us = dir < 0 ? proExpUs / 2 : (long)proExpUs * 2;
        s->set_aec_value(s, proExpLines(us));
        camWarmFrames = 2;
      } else {
        s->set_ae_level(s, constrain(filmAe + 2 * dir, -2, 2));
        camWarmFrames = 8;   // the AE moves over several frames
      }
    }
#endif
    if (captureAndSave().length() > 0) ok++;
    else break;
  }
  proReapply();   // back to the normal exposure
  LOG.printf("Bracketing: %d of 3 photos\n", ok);
  return ok == 3 ? ACT_OK : ACT_FAIL;
}
