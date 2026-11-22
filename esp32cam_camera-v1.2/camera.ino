// ============================================================
// CAMERA INIT
// ============================================================

static int camDefaultGain = 2;   // sensor's boot AGC ceiling, used when a film says gain = -1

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
  config.xclk_freq_hz = 20000000;
  config.pixel_format = PIXFORMAT_JPEG;

  // UXGA (1600x1200) requires PSRAM — fall back to SVGA without it
  if (psramFound()) {
    config.frame_size   = FRAMESIZE_UXGA;
    config.jpeg_quality = 8;
    config.fb_count     = 2;
    LOG.println("PSRAM found — UXGA mode");
  } else {
    config.frame_size   = FRAMESIZE_SVGA;
    config.jpeg_quality = 10;
    config.fb_count     = 1;
    LOG.println("No PSRAM — SVGA fallback");
  }

  esp_err_t err = esp_camera_init(&config);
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
