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
bool recoverCamera() {
  if (cameraOK) return true;
  static unsigned long lastTry = 0;
  if (lastTry && millis() - lastTry < 15000) return false;
  lastTry = millis();
  LOG.println("Camera isn't running: trying to start it again");
  cameraOK = initCamera();
  if (cameraOK) applyCurrentFilmLook();
  return cameraOK;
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

  LOG.printf("Memory: heap free %u, largest block %u, PSRAM %u\n", (unsigned)ESP.getFreeHeap(),
             (unsigned)ESP.getMaxAllocHeap(), (unsigned)ESP.getPsramSize());

  // UXGA (1600x1200) requires PSRAM — fall back to SVGA without it
  if (psramFound()) {
    config.frame_size   = FRAMESIZE_UXGA;
    config.jpeg_quality = 10;   // was 8: about a quarter smaller files, no visible difference
    config.fb_count     = 2;
    // Keep the newest frame in the buffers (not the oldest), so a shot only has
    // to wait about one frame instead of flushing stale ones.
    config.grab_mode    = CAMERA_GRAB_LATEST;
    LOG.println("PSRAM found — UXGA mode");
  } else {
    // Measured on a real board without PSRAM: the driver's default is to put the
    // frame buffer in PSRAM, so it MUST be told to use DRAM or init fails with
    // "frame buffer malloc failed". The largest free DRAM block is ~110 KB and Wi-Fi
    // and BLE need the rest, so stay at VGA (a ~60 KB JPEG buffer), not SVGA (~96 KB).
    config.fb_location  = CAMERA_FB_IN_DRAM;
    config.frame_size   = FRAMESIZE_VGA;
    config.jpeg_quality = 10;
    config.fb_count     = 1;
    LOG.println("No PSRAM — VGA, frame buffer in DRAM");
  }

  // Up to three starts: the driver's normal way, then after a short power
  // cycle, then after a long one at the slow clock. The sensor sometimes stops
  // answering register writes; a marginal ribbon connection looks the same.
  esp_log_level_set("gpio", ESP_LOG_NONE);   // the driver's ISR-service message is harmless noise
  pinMode(PWDN_GPIO_NUM, OUTPUT);
  digitalWrite(PWDN_GPIO_NUM, LOW);          // sensor powered (it may have been shut down before a restart)
  delay(200);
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
  if (err == ESP_OK) xclkHz = config.xclk_freq_hz;   // keep a clock that worked
  esp_log_level_set("gpio", ESP_LOG_ERROR);
  if (err != ESP_OK) {
    LOG.printf("Camera init failed: 0x%x\n", err);
    return false;
  }

  // OV2640 default tuning
  sensor_t* s = esp_camera_sensor_get();
  s->set_vflip(s, 0);
  s->set_hmirror(s, 0);
  s->set_brightness(s, 1);
  s->set_saturation(s, 0);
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
  LOG.printf("Film look applied: %s\n", FILM_DEFAULTS[idx].id);
}

// Apply the look that matches the current mode / loaded roll.
void applyCurrentFilmLook() {
  applyFilmLook(digitalMode ? String(DEFAULT_FILM_ID) : rollFilm);
}
