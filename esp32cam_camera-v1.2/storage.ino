// ============================================================
// SD CARD INIT
// ============================================================

// ---- free space (status `sdf` / `sdt` / `lkb`) ----
// Refreshed from the main loop when something changed, not on every status build: the first
// free-space query on a big card can take a moment.
int  sdFreeMB = -1, sdTotalMB = -1;   // -1 = no card (or not known yet)
int  lastPhotoKB = 0;                  // size of the newest photo, for the "photos left" estimate
static bool sdSpaceDirty = true;

void sdMarkDirty() { sdSpaceDirty = true; }

void sdSpaceLoop() {
  if (!sdSpaceDirty) return;
  sdSpaceDirty = false;
  if (!sdCardOK) return;   // no card: stays -1; parked in standby: keeps the last values
  uint64_t total = SD_MMC.totalBytes(), used = SD_MMC.usedBytes();
  sdTotalMB = (int)(total >> 20);
  sdFreeMB  = (int)((total > used ? total - used : 0) >> 20);
}

// Mount the card only (no photo scan): used at boot and to bring it back after standby.
bool sdMount() {
#if FEATURE_SIM
  if (!LittleFS.begin(true)) { LOG.println("SIM: LittleFS mount failed"); return false; }
  LOG.println("SIM: LittleFS plays the SD card");
  return true;
#else
  // AI-Thinker uses 1-bit SD_MMC mode to free up GPIO13
  // Try the library's 40 MHz clock first, then slower clocks for cards or
  // boards that can't keep up at full speed (technique from jacey00001/charm-cam).
  const int freqsKhz[] = {SDMMC_FREQ_HIGHSPEED, SDMMC_FREQ_DEFAULT, 10000};
  bool mounted = false;
  for (int f : freqsKhz) {
    if (SD_MMC.begin("/sdcard", true, false, f)) {
      mounted = true;
      if (f != SDMMC_FREQ_HIGHSPEED) LOG.printf("SD mounted at the slower %d kHz clock\n", f);
      break;
    }
    SD_MMC.end();
  }
  // GPIO4 is the card's DAT1 as well as the flash LED: the driver can leave it floating or pulled up
  // (a faint glow or a flicker on every mount, also on each wake from standby). Drive it low again.
  pinMode(LED_FLASH_PIN, OUTPUT);
  digitalWrite(LED_FLASH_PIN, LOW);
  if (!mounted) {
    LOG.println("SD Card mount failed");
    return false;
  }
  if (SD_MMC.cardType() == CARD_NONE) {
    LOG.println("No SD card attached");
    return false;
  }
  LOG.printf("SD card OK — %lluMB\n", SD_MMC.cardSize() / (1024 * 1024));
  return true;
#endif
}

bool initSD() {
  if (!sdMount()) return false;

  // Count existing photos (for display) and find the highest digital_N
  // index, so new captures never reuse a filename after deletions.
  File root = SD_MMC.open("/photos");
  if (!root) SD_MMC.mkdir("/photos");
  else {
    File file = root.openNextFile();
    while (file) {
      if (!file.isDirectory()) {
        photoCount++;
        String name = file.name();
        if (name.startsWith("digital_") && name.endsWith(".jpg")) {
          int n = name.substring(8, name.length() - 4).toInt();
          if (n > digitalSeq) digitalSeq = n;
        }
      }
      file = root.openNextFile();
    }
    root.close();
  }
  return true;
}

// ============================================================
// PATH HELPERS
// ============================================================

static String sanitizePath(String input) {
  input.replace("..", "");
  input.replace("/", "");
  return input;
}

// ============================================================
// FILE OPERATIONS
// ============================================================

// Removes the files directly inside a folder. Names are collected first,
// since changing a folder while listing it is fragile on FAT.
static void removeFilesIn(const String& dirPath) {
  String names[ROLL_SIZE + 8];
  int n = 0;
  File dir = SD_MMC.open(dirPath);
  if (!dir) return;
  File f = dir.openNextFile();
  while (f && n < ROLL_SIZE + 8) {
    if (!f.isDirectory()) names[n++] = String(f.name());
    f.close();
    f = dir.openNextFile();
  }
  dir.close();
  for (int i = 0; i < n; i++) SD_MMC.remove(dirPath + "/" + names[i]);
  sdMarkDirty();
}

void clearRollFolder() {
  if (!sdCardOK) return;
  SD_MMC.mkdir("/roll");
  removeFilesIn("/roll");
}

bool deleteFolderContents(const String& dirPath) {
  sdMarkDirty();
  // Collect a batch of names, delete them, repeat: changing a folder while
  // listing it is fragile on FAT.
  for (int pass = 0; pass < 64; pass++) {
    File dir = SD_MMC.open(dirPath);
    if (!dir || !dir.isDirectory()) return false;
    String names[48];
    bool isDir[48];
    int n = 0;
    File entry = dir.openNextFile();
    while (entry && n < 48) {
      names[n] = String(entry.name());
      isDir[n] = entry.isDirectory();
      n++;
      entry.close();
      entry = dir.openNextFile();
    }
    dir.close();
    if (n == 0) return true;
    for (int i = 0; i < n; i++) {
      String fullPath = dirPath + "/" + names[i];
      bool ok = isDir[i] ? (deleteFolderContents(fullPath) && SD_MMC.rmdir(fullPath.c_str()))
                         : SD_MMC.remove(fullPath.c_str());
      if (!ok) return false;
    }
  }
  return false;
}

bool deleteDevelopedRoll(const String& dirName) {
  if (!sdCardOK || dirName.length() == 0) return false;
  String safeDir = sanitizePath(dirName);
  if (safeDir.length() == 0) return false;

  String path = "/photos/" + safeDir;
  if (!deleteFolderContents(path)) return false;
  return SD_MMC.rmdir(path.c_str());
}

bool deleteDevelopedPhoto(const String& fileName, const String& dirName) {
  if (!sdCardOK || fileName.length() == 0) return false;
  String safeName = sanitizePath(fileName);
  if (safeName.length() == 0) return false;

  String path = "/photos/" + safeName;
  if (dirName.length() > 0) {
    String safeDir = sanitizePath(dirName);
    if (safeDir.length() == 0) return false;
    path = "/photos/" + safeDir + "/" + safeName;
  }

  bool ok = SD_MMC.remove(path.c_str());
  sdMarkDirty();
  // Keep the top-level photo counter in sync (index sequence is untouched)
  if (ok && dirName.length() == 0 && photoCount > 0) photoCount--;
  return ok;
}

bool renameRoll(const String& oldDir, const String& newName) {
  if (!sdCardOK || oldDir.length() == 0 || newName.length() == 0) return false;
  String safeOld = sanitizePath(oldDir);
  String safeNew = sanitizePath(newName);
  if (safeOld.length() == 0 || safeNew.length() == 0) return false;
  String oldPath = "/photos/" + safeOld;
  String newPath = "/photos/" + safeNew;
  return SD_MMC.rename(oldPath.c_str(), newPath.c_str());
}

// ============================================================
// ROLL MANAGEMENT
// ============================================================

void startRoll(const String& film) {
  rollFilm      = film;
  rollDeveloped = false;
  rollFrames    = 0;
  clearRollFolder();
  saveRollState();
  applyFilmLook(film);
  signalNewRollLoaded();
}

bool developCurrentRoll(String& rollDirName, String& developedJson, String& error) {
  sdMarkDirty();
  if (digitalMode)      { error = "digital_mode"; return false; }
  if (rollFilm == "")   { error = "no_roll";      return false; }
  if (rollFrames == 0)  { error = "empty";         return false; }
  if (rollDeveloped)    { error = "already";       return false; }
  if (!sdCardOK)        { error = "no_sd";         return false; }

  rollCount++;
  rollDirName = "r" + String(rollCount < 10 ? "0" : "") + String(rollCount) + "_" + rollFilm;
  String rollDirPath = "/photos/" + rollDirName;
  SD_MMC.mkdir("/photos");
  SD_MMC.mkdir(rollDirPath.c_str());

  developedJson = "[";
  bool first = true;
  File dir = SD_MMC.open("/roll");
  if (dir) {
    File f = dir.openNextFile();
    while (f) {
      String fname = String(f.name());
      String src   = "/roll/"    + fname;
      String dst   = rollDirPath + "/" + fname;
      f.close();
      File in = SD_MMC.open(src, FILE_READ);
      if (in) {
        File out = SD_MMC.open(dst, FILE_WRITE);
        if (out) {
          uint8_t buf[512];
          size_t n;
          while ((n = in.read(buf, sizeof(buf))) > 0) out.write(buf, n);
          out.close();
          SD_MMC.remove(src);
          if (!first) developedJson += ",";
          developedJson += "{\"name\":\"" + fname + "\"}";
          first = false;
        }
        in.close();
      }
      f = dir.openNextFile();
    }
  }
  developedJson += "]";
  rollDeveloped = true;
  saveRollState();
  LOG.printf("Roll #%d developed: %s, %d frames -> /photos/%s\n",
    rollCount, rollFilm.c_str(), rollFrames, rollDirName.c_str());
  return true;
}

// ============================================================
// JPEG EXIF HELPER
// Puts an EXIF APP1 segment (orientation, and the capture time once the phone has set the
// clock; see exif.h / clock.ino) right after SOI, then the rest of the JPEG. No decode, no re-encode.
// ============================================================

static void writeJpegWithExif(File& file, const uint8_t* buf, size_t len, uint8_t orientation) {
  char dt[20], off[7];
  bool dated = clockStamp(dt, off);
  uint8_t seg[EXIF_APP1_MAX];
  size_t n = buildExifApp1(seg, orientation, dated ? dt : nullptr, dated ? off : nullptr, lastExpUs, lastIso);
  file.write(buf, 2);                   // SOI marker (FF D8) — must come first
  file.write(seg, n);                   // EXIF APP1 segment
  file.write(buf + 2, len - 2);         // Rest of JPEG (everything after SOI)
}

// ============================================================
// CAPTURE & SAVE
// ============================================================

// Analog needs a loaded, unfinished roll.
static bool canExpose() {
  return digitalMode || (rollFilm != "" && !rollDeveloped && rollFrames < ROLL_SIZE);
}

// Refuse instead of writing a broken file: no card, or less than SD_MIN_FREE_MB left.
static bool storageReady(bool warn) {
  if (!sdCardOK) {
    if (warn) { LOG.println("No SD card: photo not taken"); blinkStatusWarning(3, 100, 100); }
    return false;
  }
  if (sdFreeMB >= 0 && sdFreeMB < SD_MIN_FREE_MB) {
    if (warn) { LOG.println("SD card full: photo not taken"); blinkStatusWarning(3, 100, 100); }
    return false;
  }
  return true;
}

#if !FEATURE_SIM
// One frame from the sensor (warm-up frames, flash). Caller holds camLock + streamBeforeCapture
// and returns the frame buffer.
static camera_fb_t* exposeFrame() {
  // With CAMERA_GRAB_LATEST the newest frame is returned; drop one more so a
  // film look that was just applied has reached the image.
  int drop = 1 + camWarmFrames;   // more after a sensor start: auto exposure / white balance need a few frames
  camWarmFrames = 0;
  for (int i = 0; i < drop; i++) {
    unsigned long t0 = millis();
    camera_fb_t* stale = esp_camera_fb_get();
    if (stale) esp_camera_fb_return(stale);
    if (drop > 1) LOG.printf("warm-up frame %d: %lu ms\n", i + 1, millis() - t0);
  }

  if (flashEnabled) digitalWrite(LED_FLASH_PIN, HIGH);
  delay(100);
  camera_fb_t* fb = esp_camera_fb_get();
  if (flashEnabled) digitalWrite(LED_FLASH_PIN, LOW);
  if (fb) proReadExposure();   // what the sensor used for this frame (EXIF, status)
  else LOG.println("Frame capture failed");
  return fb;
}

static bool cameraReady() {
  if (cameraIdleOff) sensorWake();
  if (!cameraOK && !recoverCamera()) {
    LOG.println("Camera is not running");
    return false;
  }
  return true;
}
#endif

// Name the next photo, count it and write it to the card.
static String saveFrame(const uint8_t* frameBuf, size_t frameLen) {
  powerNoteActivity();
  photoCount++;
  String path;
  if (digitalMode) {
    // Next free index; the exists() check guards against any file the
    // startup scan missed (e.g. copied onto the card manually).
    do {
      digitalSeq++;
      path = "/photos/digital_" + String(digitalSeq) + ".jpg";
    } while (sdCardOK && SD_MMC.exists(path));
    saveDigitalSeq();   // never reuse a name, even after the newest photo is deleted
  } else {
    rollFrames++;
    saveRollState();
    path = "/roll/" + rollFilm + "_" + String(rollFrames) + ".jpg";
  }

  if (sdCardOK) {
    File file = SD_MMC.open(path, FILE_WRITE);
    if (file) {
      writeJpegWithExif(file, frameBuf, frameLen, CAPTURE_ROTATION);
      file.close();
      LOG.printf("Exposed %s (%d bytes)\n", path.c_str(), (int)frameLen);
      lastPhotoKB = (int)((frameLen + 1023) / 1024);
      sdMarkDirty();
    } else {
      LOG.println("Failed to open file for writing");
    }
  }
  return path;
}

static void rollFullSignal() {
  if (!digitalMode && rollFrames >= ROLL_SIZE) blinkFlashFast(3, 80, 80);
}

String captureAndSave() {
  if (!canExpose()) return "";
  if (!storageReady(true)) return "";

#if FEATURE_SIM
  delay(100);
  String path = saveFrame(SIM_JPEG, sizeof(SIM_JPEG));
#else
  if (!cameraReady()) return "";
  // The live view (stream.ino) shares the sensor: hold it for this photo.
  camLock();
  streamBeforeCapture();
  camera_fb_t* fb = exposeFrame();
  String path;
  if (fb) {
    path = saveFrame(fb->buf, fb->len);
    esp_camera_fb_return(fb);
  }
  streamAfterCapture();
  camUnlock();
  if (!fb) return "";
#endif

  rollFullSignal();
  return path;
}

// ---- Photo held from the shutter press ------------------------
// The single shutter button takes the frame the moment it goes down (no shutter lag) and keeps a
// copy in PSRAM; on release it is saved (a tap) or dropped (a hold: flash / film / pairing), so a
// hold never leaves a photo or uses a film frame. The camera lock is not held meanwhile.
static uint8_t* heldJpeg = nullptr;
static size_t   heldLen  = 0;

void photoHoldDrop() {
  if (heldJpeg) free(heldJpeg);
  heldJpeg = nullptr;
  heldLen = 0;
}

// False when the photo cannot be taken now (the release then goes through actionCapture, which
// gives the usual warnings) or there is no room for the copy.
bool photoHoldTake() {
  photoHoldDrop();
  if (!canExpose() || !storageReady(false)) return false;
#if FEATURE_SIM
  heldJpeg = (uint8_t*)malloc(sizeof(SIM_JPEG));
  if (!heldJpeg) return false;
  memcpy(heldJpeg, SIM_JPEG, sizeof(SIM_JPEG));
  heldLen = sizeof(SIM_JPEG);
#else
  if (!psramFound() || !cameraReady()) return false;
  camLock();
  streamBeforeCapture();
  camera_fb_t* fb = exposeFrame();
  if (fb) {
    heldJpeg = (uint8_t*)ps_malloc(fb->len);
    if (heldJpeg) {
      memcpy(heldJpeg, fb->buf, fb->len);
      heldLen = fb->len;
    }
    esp_camera_fb_return(fb);
  }
  streamAfterCapture();
  camUnlock();
#endif
  return heldJpeg != nullptr;
}

bool photoHeld() { return heldJpeg != nullptr; }

// Save the held frame as the next photo ("" if there is none or it cannot be stored any more).
String photoHoldSave() {
  if (!heldJpeg) return "";
  String path;
  if (canExpose() && storageReady(true)) path = saveFrame(heldJpeg, heldLen);
  photoHoldDrop();
  if (path.length()) rollFullSignal();
  return path;
}
