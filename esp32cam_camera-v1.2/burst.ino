// ============================================================
// BURST — BLE `burst:<n>` (2..8, digital mode): n photos in a row as fast as the card allows,
// at VGA (or the photo size if that is smaller), stored as ordinary digital_N photos.
// Status: `buf` number of the first photo of the last burst, `bun` how many (0 = none yet).
// The app turns a burst into a looping GIF. Not while the live view runs (it owns the frame size).
// ============================================================

int burstFirst = 0, burstCount = 0;

ActionResult actionBurst(const String& arg) {
  if (arg.length() != 1 || arg[0] < '2' || arg[0] > '8') return ACT_BAD;
  if (!digitalMode || streamRunning()) return ACT_BLOCKED;
  const int n = arg[0] - '0';
  const int size = photoSizeActive < 1 ? photoSizeActive : 1;   // VGA
  const bool resize = size != photoSizeActive;
#if !FEATURE_SIM
  if (!recoverCamera()) return ACT_FAIL;   // also wakes the sensor
  sensor_t* s = esp_camera_sensor_get();
  if (resize && s) {
    camLock();
    s->set_framesize(s, FRAMESIZE_VGA);
    proApplySensor();   // the night clock divider is rewritten by a size change
    camWarmFrames += 2;
    camUnlock();
  }
#endif
  const int first = digitalSeq + 1;
  int ok = 0;
  unsigned long t0 = millis();
  for (int i = 0; i < n; i++) {
    if (captureAndSave().length() == 0) break;
    ok++;
  }
#if !FEATURE_SIM
  if (resize && s) {
    camLock();
    s->set_framesize(s, (framesize_t)PHOTO_FRAMESIZE[photoSizeActive]);
    proApplySensor();
    camWarmFrames += 2;
    camUnlock();
  }
#endif
  if (ok > 0) {
    burstFirst = first;
    burstCount = ok;
  }
  LOG.printf("Burst: %d of %d photos in %lu ms\n", ok, n, millis() - t0);
  return ok == n ? ACT_OK : ACT_FAIL;
}
