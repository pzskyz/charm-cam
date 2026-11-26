// ============================================================
// CAMERA INIT
// ============================================================

static int camDefaultGain = 2;   // sensor's boot AGC ceiling, used when a film says gain = -1

#if !FEATURE_SIM
// The AI-Thinker board's PWDN line (GPIO32) switches the sensor's power. The
// driver only switches it on, so after a software restart (OTA, settings saved)
// the sensor is still running with its old state and the driver's probe can
// fail with "camera not supported". A power-on reset never has this problem;
// cycling the power first makes every start a clean start.
// (Technique taken from github.com/jacey00001/charm-cam.)
static void powerCycleSensor(unsigned long offMs) {
  pinMode(PWDN_GPIO_NUM, OUTPUT);
  digitalWrite(PWDN_GPIO_NUM, HIGH);   // sensor off
  delay(offMs);
  digitalWrite(PWDN_GPIO_NUM, LOW);    // sensor on
  delay(100);
}

// The sensor's control bus (SCCB, I2C on GPIO26/27). If the sensor was left
// mid-transaction it holds the data line low and every later write times out.
// Clocking the bus until the sensor lets go, then a stop condition, frees it.
static void recoverSccbBus() {
  pinMode(SIOD_GPIO_NUM, INPUT_PULLUP);
  pinMode(SIOC_GPIO_NUM, OUTPUT_OPEN_DRAIN);
  digitalWrite(SIOC_GPIO_NUM, HIGH);
  delayMicroseconds(10);
  bool wasStuck = digitalRead(SIOD_GPIO_NUM) == LOW;
  for (int i = 0; i < 16 && digitalRead(SIOD_GPIO_NUM) == LOW; i++) {
    digitalWrite(SIOC_GPIO_NUM, LOW);
    delayMicroseconds(10);
    digitalWrite(SIOC_GPIO_NUM, HIGH);
    delayMicroseconds(10);
  }
  pinMode(SIOD_GPIO_NUM, OUTPUT_OPEN_DRAIN);   // stop condition: data low -> high while clock is high
  digitalWrite(SIOD_GPIO_NUM, LOW);
  delayMicroseconds(10);
  digitalWrite(SIOC_GPIO_NUM, HIGH);
  delayMicroseconds(10);
  digitalWrite(SIOD_GPIO_NUM, HIGH);
  delayMicroseconds(10);
  pinMode(SIOD_GPIO_NUM, INPUT);
  pinMode(SIOC_GPIO_NUM, INPUT);
  if (wasStuck) LOG.println("Camera control bus was held low; released it");
}

// Sensor clock: 20 MHz normally; 10 MHz is a last-resort fallback that is kept
// once it was needed, since it makes the control bus far more tolerant.
static int xclkHz = 20000000;
#endif

bool cameraIdleOff = false;   // sensor clock slowed by the idle policy (power.ino); the driver keeps running
#ifndef IDLE_XCLK_MHZ
#define IDLE_XCLK_MHZ 5   // sensor clock while idle (normal 20)
#endif
void applyCurrentFilmLook();
int  camWarmFrames = 0;      // frames to drop at the next shot: auto exposure is still settling after a start

// Before a software restart: stop the driver and power the sensor down.
void shutdownCamera() {
#if !FEATURE_SIM
  if (cameraOK) {
    esp_camera_deinit();
    cameraOK = false;
  }
  pinMode(PWDN_GPIO_NUM, OUTPUT);
  digitalWrite(PWDN_GPIO_NUM, HIGH);
#endif
}

// A shot requested while the camera isn't running tries to start it again, at
// most once every 15 s, so a flaky start doesn't need a power cycle.
// Idle policy: the sensor clock (XCLK) is slowed down, not the sensor stopped. The sensor keeps
// streaming JPEG frames, just slowly, so it dissipates less and the driver stays in sync.
// (Tried first and failed on hardware: stopping and re-initialising the driver, and the PWDN pin.
// In both cases only one frame arrived after the restart and every later esp_camera_fb_get() timed
// out after 4 s.) Waking restores the clock; the next shot drops a few frames while exposure settles.
#if !FEATURE_SIM
static void sensorTuning(sensor_t* s) {
  s->set_vflip(s, 0);
  s->set_hmirror(s, 0);
  s->set_brightness(s, 1);
  s->set_saturation(s, 0);
  // Sensor corrections that are cheap and only help: lens shading (dark corners),
  // bad / white pixel cancel, gamma, down-size filter.
  s->set_lenc(s, 1);
  s->set_bpc(s, 1);
  s->set_wpc(s, 1);
  s->set_raw_gma(s, 1);
  s->set_dcw(s, 1);
}
#endif

#ifndef IDLE_PWDN
#define IDLE_PWDN 0   // 0: slow the sensor clock while idle (next shot ~0.8 s). 1: hardware standby through PWDN, coolest but the next shot takes ~3 s (build with -DIDLE_PWDN=1)
#endif

void sensorStandby() {
#if !FEATURE_SIM
#if IDLE_PWDN
  pinMode(PWDN_GPIO_NUM, OUTPUT);
  digitalWrite(PWDN_GPIO_NUM, HIGH);
#else
  sensor_t* s = esp_camera_sensor_get();
  if (s) s->set_xclk(s, LEDC_TIMER_0, IDLE_XCLK_MHZ);
#endif
#endif
  cameraIdleOff = true;
}

void sensorWake() {
  if (!cameraIdleOff) return;
#if !FEATURE_SIM
#if IDLE_PWDN
  digitalWrite(PWDN_GPIO_NUM, LOW);
  delay(30);
  // Same steps the driver does at start: reset, then the output format, size and quality
  // (the registers may not survive the standby).
  sensor_t* s = esp_camera_sensor_get();
  if (s) {
    framesize_t fs = (framesize_t)s->status.framesize;
    int q = s->status.quality;
    s->reset(s);
    delay(10);
    s->set_pixformat(s, PIXFORMAT_JPEG);
    s->set_framesize(s, fs);
    s->set_quality(s, q);
    sensorTuning(s);
  }
  applyCurrentFilmLook();
#else
  sensor_t* s = esp_camera_sensor_get();
  int mhz = camAwakeXclkMhz();   // normal, or the slow night clock (pro.ino)
  if (s) s->set_xclk(s, LEDC_TIMER_0, mhz);
  nightNoteXclk(mhz);
#endif
#endif
  cameraIdleOff = false;
  camWarmFrames = 4;
  LOG.println("Sensor back on");
}

bool recoverCamera() {
  if (cameraIdleOff) sensorWake();
  if (cameraOK) return true;
  if (cameraSuspendedForWifi) return false;   // stopped on purpose while the hotspot runs
  static unsigned long lastTry = 0;
  if (lastTry && millis() - lastTry < 15000) return false;
  lastTry = millis();
  LOG.println("Camera isn't running: trying to start it again");
  cameraOK = initCamera();
  if (cameraOK) applyCurrentFilmLook();
  return cameraOK;
}

// Largest photo size this board can hold (index into PHOTO_SIZE_ID).
int photoSizeMax() {
#if FEATURE_SIM
  return PHOTO_SIZE_COUNT - 1;
#else
  // Measured on a board whose PSRAM does not answer (psramInit() fails): with the SD card and BLE
  // running, SVGA's ~96 KB JPEG buffer does not fit any more (camera start fails with ESP_FAIL).
  return psramFound() ? PHOTO_SIZE_COUNT - 1 : 1;
#endif
}

bool initCamera() {
#if FEATURE_SIM
  LOG.println("SIM: no camera, using fake frames");
  return true;
#else
  camera_config_t config = {};  // zero-init prevents crash from garbage
  config.ledc_channel = LEDC_CHANNEL_0;
  config.ledc_timer   = LEDC_TIMER_0;
  config.pin_d0       = Y2_GPIO_NUM;
  config.pin_d1       = Y3_GPIO_NUM;
  config.pin_d2       = Y4_GPIO_NUM;
  config.pin_d3       = Y5_GPIO_NUM;
  config.pin_d4       = Y6_GPIO_NUM;
  config.pin_d5       = Y7_GPIO_NUM;
  config.pin_d6       = Y8_GPIO_NUM;
  config.pin_d7       = Y9_GPIO_NUM;
  config.pin_xclk     = XCLK_GPIO_NUM;
  config.pin_pclk     = PCLK_GPIO_NUM;
  config.pin_vsync    = VSYNC_GPIO_NUM;
  config.pin_href     = HREF_GPIO_NUM;
  config.pin_sccb_sda = SIOD_GPIO_NUM;
  config.pin_sccb_scl = SIOC_GPIO_NUM;
  config.pin_pwdn     = PWDN_GPIO_NUM;
  config.pin_reset    = RESET_GPIO_NUM;
  config.xclk_freq_hz = xclkHz;
  config.pixel_format = PIXFORMAT_JPEG;

  if (!psramFound()) {
    bool tried = psramInit();   // probe: is PSRAM really absent, or did the automatic init fail?
    LOG.printf("PSRAM probe: psramInit=%d found=%d\n", tried ? 1 : 0, psramFound() ? 1 : 0);
  }
  LOG.printf("Memory: heap free %u, largest block %u, PSRAM %u\n", (unsigned)ESP.getFreeHeap(),
             (unsigned)ESP.getMaxAllocHeap(), (unsigned)ESP.getPsramSize());

  static const framesize_t FS[] = {FRAMESIZE_QVGA, FRAMESIZE_VGA, FRAMESIZE_SVGA, FRAMESIZE_XGA, FRAMESIZE_SXGA, FRAMESIZE_UXGA};
  const bool hasPsram = psramFound();
  const int maxSize = photoSizeMax();
  int want = photoSizeIdx < 0 ? (hasPsram ? PHOTO_SIZE_COUNT - 1 : 1) : photoSizeIdx;
  if (want > maxSize) want = maxSize;

  // UXGA (1600x1200) requires PSRAM; without it the JPEG buffer lives in DRAM
  if (hasPsram) {
    config.frame_size   = FS[want];
    config.jpeg_quality = 6;    // 0 = best .. 63. 4 made the driver stop delivering frames after a few idle seconds ("Frame capture failed", every shot until reboot); 6 verified stable, ~200 KB per UXGA shot, 10 was ~110 KB .. 63. 4 is the practical floor: below it the OV2640 can overflow the frame buffer and corrupt frames
    config.fb_count     = 2;
    // Keep the newest frame in the buffers (not the oldest), so a shot only has
    // to wait about one frame instead of flushing stale ones.
    config.grab_mode    = CAMERA_GRAB_LATEST;
    LOG.printf("PSRAM found — %s\n", PHOTO_SIZE_ID[want]);
  } else {
    // Measured on a real board without PSRAM: the driver's default is to put the
    // frame buffer in PSRAM, so it MUST be told to use DRAM or init fails with
    // "frame buffer malloc failed". The largest free DRAM block is ~110 KB and Wi-Fi
    // and BLE need the rest, so the largest size here is SVGA (a ~96 KB JPEG buffer).
    config.fb_location  = CAMERA_FB_IN_DRAM;
    config.frame_size   = FS[want];
    config.jpeg_quality = 10;
    config.fb_count     = 1;
    LOG.printf("No PSRAM — %s, frame buffer in DRAM\n", PHOTO_SIZE_ID[want]);
  }

  // Up to three starts: the driver's normal way, then after a short power
  // cycle, then after a long one at the slow clock. The sensor sometimes stops
  // answering register writes; a marginal ribbon connection looks the same.
  esp_log_level_set("gpio", ESP_LOG_NONE);   // the driver's ISR-service message is harmless noise
  pinMode(PWDN_GPIO_NUM, OUTPUT);
  powerCycleSensor(30);                      // clean start every time (a sensor left running by a warm reset fails the first probe, +0.6 s)
  delay(50);
  esp_err_t err = ESP_FAIL;
  for (int attempt = 1; attempt <= 3 && err != ESP_OK; attempt++) {
    if (attempt == 2) { recoverSccbBus(); powerCycleSensor(100); delay(200); }
    if (attempt == 3) {
      recoverSccbBus();
      powerCycleSensor(500);
      delay(500);
      config.xclk_freq_hz = 10000000;
    }
    err = esp_camera_init(&config);
    if (err != ESP_OK) LOG.printf("Camera start attempt %d failed: 0x%x\n", attempt, err);
    else if (attempt > 1) LOG.printf("Camera started on attempt %d%s\n", attempt, attempt == 3 ? " at the 10 MHz clock" : "");
  }
  // Not enough memory for the chosen size: step down until it starts.
  while ((err == ESP_FAIL || err == ESP_ERR_NO_MEM) && !hasPsram && want > 0) {   // only a memory failure, never a sensor one
    want--;
    config.frame_size = FS[want];
    LOG.printf("Camera: trying %s\n", PHOTO_SIZE_ID[want]);
    err = esp_camera_init(&config);
  }
  if (err == ESP_OK) {
    xclkHz = config.xclk_freq_hz;   // keep a clock that worked
    photoSizeActive = want;
  }
  esp_log_level_set("gpio", ESP_LOG_ERROR);
  if (err != ESP_OK) {
    LOG.printf("Camera init failed: 0x%x\n", err);
    return false;
  }

  // OV2640 default tuning
  sensor_t* s = esp_camera_sensor_get();
  sensorTuning(s);
  camDefaultGain = s->status.gainceiling;

  LOG.println("Camera initialised OK");
  return true;
#endif
}

// ============================================================
// FILM LOOK
// ============================================================

// Index of a film id in the film table, or -1 if unknown.
int findFilmIndex(const String& id) {
  for (int i = 0; i < FILM_COUNT; i++) {
    if (id == FILM_DEFAULTS[i].id) return i;
  }
  return -1;
}

// Push a film preset into the sensor ISP. Unknown ids fall back to the default.
void applyFilmLook(const String& id) {
  int idx = findFilmIndex(id);
  if (idx < 0) idx = findFilmIndex(DEFAULT_FILM_ID);
#if IDLE_PWDN
  if (cameraIdleOff) return;   // sensor in standby: sensorWake() applies the look
#endif
  // Flat mode: ignore the film's sensor settings, send a soft neutral frame.
  static const FilmParams FLAT = { 0, -1, -1, 0, 0, 0, -1, 0 };
  const FilmParams& f = flatMode ? FLAT : filmParams[idx];
#if !FEATURE_SIM
  sensor_t* s = esp_camera_sensor_get();
  if (!s) return;
  // The driver's brightness / contrast / saturation / effect setters each write
  // the whole SDE_CTRL register (0x00) and contrast and brightness share Y-offset
  // registers, so the last call wins. Order: contrast, saturation, brightness,
  // effect, then rewrite SDE_CTRL once with every enable bit set.
  s->set_contrast(s, f.contrast);
  s->set_saturation(s, f.saturation);
  s->set_brightness(s, f.brightness);
  s->set_special_effect(s, f.effect);
  {
    static const uint8_t EFFECT_BITS[7] = { 0x00, 0x40, 0x18, 0x18, 0x18, 0x18, 0x18 };
    uint8_t sde = (f.effect >= 0 && f.effect < 7 ? EFFECT_BITS[f.effect] : 0x00) | 0x06;
    s->set_reg(s, 0x7C, 0xFF, 0x00);   // BPADDR = SDE_CTRL index
    s->set_reg(s, 0x7D, 0xFF, sde);    // BPDATA = enables | effect
  }
  s->set_whitebal(s, 1);
  s->set_awb_gain(s, 1);
  s->set_wb_mode(s, f.wb);
  s->set_ae_level(s, f.ae);
  s->set_gainceiling(s, (gainceiling_t)(f.gain < 0 ? camDefaultGain : f.gain));
#endif
  proApplySensor();   // pro mode overrides (digital), JPEG quality
  LOG.printf("Film look applied: %s\n", FILM_DEFAULTS[idx].id);
}

// Apply the look that matches the current mode / loaded roll.
void applyCurrentFilmLook() {
  applyFilmLook(digitalMode ? digitalFilm : rollFilm);
}
