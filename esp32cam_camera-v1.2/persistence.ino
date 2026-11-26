// ============================================================
// PERSISTENCE — App settings & roll state (NVS)
// ============================================================

void loadAppSettings() {
  prefs.begin("cfg", true);
  digitalMode  = prefs.getBool("digital", false);
  flashEnabled = prefs.getBool("flash", true);
  flatMode     = prefs.getBool("flat", false);
  digitalFilm  = prefs.getString("dfilm", DEFAULT_FILM_ID);
  if (findFilmIndex(digitalFilm) < 0) digitalFilm = DEFAULT_FILM_ID;
  photoSizeIdx = prefs.getInt("psize", -1);   // (older test builds used "fsz"/"fcap": ignored)
  idleSec       = prefs.getInt("isl", 10);
  proExpUs     = prefs.getInt("pexp", 0);
  proIso       = prefs.getInt("piso", 0);
  proWb        = prefs.getInt("pwb", -1);
  proBracket   = prefs.getBool("pbkt", false);
  jpegQ        = prefs.getInt("jq", 0);
  proNight     = prefs.getInt("pnt", 0);
  if (proNight < 0 || proNight > 2) proNight = 0;
  if (jpegQ < 0 || jpegQ > 2) jpegQ = 0;
  if (proWb < -1 || proWb > 4) proWb = -1;
  digitalSeq   = prefs.getInt("dseq", 0);   // the SD scan in initSD() can only raise it
  apSsid       = prefs.getString("ssid", DEFAULT_AP_SSID);
  apPassword   = prefs.getString("pass", DEFAULT_AP_PASSWORD);
  prefs.end();

  if (apSsid.length() == 0) apSsid = DEFAULT_AP_SSID;
  if (apSsid.length() > 32) apSsid = apSsid.substring(0, 32);
  if (!(apPassword.length() == 0 || apPassword.length() >= 8)) apPassword = DEFAULT_AP_PASSWORD;
  if (apPassword.length() > 63) apPassword = apPassword.substring(0, 63);
}

void saveAppSettings() {
  prefs.begin("cfg", false);
  prefs.putBool("digital", digitalMode);
  prefs.putBool("flash",   flashEnabled);
  prefs.putBool("flat",    flatMode);
  prefs.putString("dfilm", digitalFilm);
  prefs.putInt("psize",   photoSizeIdx);
  prefs.putInt("isl",     idleSec);
  prefs.putInt("pexp",    proExpUs);
  prefs.putInt("piso",    proIso);
  prefs.putInt("pwb",     proWb);
  prefs.putBool("pbkt",   proBracket);
  prefs.putInt("jq",      jpegQ);
  prefs.putInt("pnt",     proNight);
  prefs.putString("ssid", apSsid);
  prefs.putString("pass", apPassword);
  prefs.end();
}

void saveRollState() {
  prefs.begin("roll", false);
  prefs.putString("film",  rollFilm);
  prefs.putInt("frames",   rollFrames);
  prefs.putBool("developed", rollDeveloped);
  prefs.putInt("count",    rollCount);
  prefs.end();
}

void loadRollState() {
  prefs.begin("roll", true);
  rollFilm      = prefs.getString("film", "");
  rollFrames    = prefs.getInt("frames", 0);
  rollDeveloped = prefs.getBool("developed", false);
  rollCount     = prefs.getInt("count", 0);
  prefs.end();
  if (rollFilm.length() > 0) {
    LOG.printf("Restored roll: %s, %d/%d frames, %s (rolls: %d)\n",
      rollFilm.c_str(), rollFrames, ROLL_SIZE,
      rollDeveloped ? "developed" : "shooting", rollCount);
  }
}

// ------------------------------------------------------------
// Film preset table
// Only the numeric parameters are stored (as one blob). Ids come from
// FILM_DEFAULTS, so the blob is valid only if its size matches the
// current table; otherwise (first boot, or films added/removed in a
// new firmware) the factory defaults are used.
// ------------------------------------------------------------

void resetFilmParams() {
  for (int i = 0; i < FILM_COUNT; i++) filmParams[i] = FILM_DEFAULTS[i].params;
}

void loadFilmParams() {
  resetFilmParams();
  prefs.begin("films", true);
  size_t n = prefs.getBytesLength("params");
  if (n == sizeof(filmParams)) {
    prefs.getBytes("params", filmParams, sizeof(filmParams));
    LOG.println("Film presets loaded from NVS");
  }
  prefs.end();
}

void saveFilmParams() {
  prefs.begin("films", false);
  prefs.putBytes("params", filmParams, sizeof(filmParams));
  prefs.end();
}

// ------------------------------------------------------------
// Wi-Fi resume flag — set just before a software restart so the hotspot
// comes straight back up (settings change, OTA). Consumed at boot.
// ------------------------------------------------------------

void setWifiResume() {
  prefs.begin("cfg", false);
  prefs.putBool("wresume", true);
  prefs.end();
}

bool takeWifiResume() {
  prefs.begin("cfg", false);
  bool v = prefs.getBool("wresume", false);
  if (v) prefs.putBool("wresume", false);
  prefs.end();
  return v;
}

// Highest digital_N index ever used, so a deleted photo's name is never reused
// (reuse would overwrite a photo or show a stale cached copy).
void saveDigitalSeq() {
  prefs.begin("cfg", false);
  prefs.putInt("dseq", digitalSeq);
  prefs.end();
}
