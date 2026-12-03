// ============================================================
// OTA ROLLBACK GUARD
// After an over-the-air update the new firmware runs "on trial" (the bootloader keeps the previous
// one). The core would accept it as soon as it boots; here it is only accepted once it has shown
// that the things needed to update it again work:
//   - a bonded phone connected over BLE (the app reconnects after every update), or
//   - OTA_CONFIRM_MS of uptime with BLE advertising (an update without the app).
// Until then any reset (a crash, the watchdog, the power switch) makes the bootloader go back to
// the previous firmware. With the programming header removed this is the only way back from a
// firmware that starts but cannot be reached.
// ============================================================

#include "esp_ota_ops.h"

// verifyRollbackLater() (the core's hook: no verdict at boot, otaGuardLoop() decides) is in
// ota_hook.cpp: in a .ino the generated C++ prototype clashes with its C linkage.

static bool otaTrial = false;       // running a new image that is not confirmed yet
static bool otaPhoneSeen = false;   // a bonded phone was connected during the trial

void otaGuardInit() {
  const esp_partition_t* run = esp_ota_get_running_partition();
  esp_ota_img_states_t st;
  if (run && esp_ota_get_state_partition(run, &st) == ESP_OK && st == ESP_OTA_IMG_PENDING_VERIFY) {
    otaTrial = true;
    LOG.println("OTA: new firmware on trial (confirmed once the phone connects; a reset before that goes back)");
  }
}

bool otaOnTrial() { return otaTrial; }

static void otaConfirm(const char* why) {
  if (!otaTrial) return;
  if (esp_ota_mark_app_valid_cancel_rollback() == ESP_OK) {
    otaTrial = false;
    LOG.printf("OTA: firmware %s confirmed (%s)\n", FW_VERSION, why);
  } else {
    LOG.println("OTA: could not confirm the firmware");
  }
}

void otaGuardLoop() {
  if (!otaTrial) return;
  unsigned long up = millis();
#if FEATURE_BLE
  if (bleTrustedMask != 0) otaPhoneSeen = true;
  if (otaPhoneSeen && up >= OTA_CONFIRM_PHONE_MS) { otaConfirm("phone connected"); return; }
  if (bleAdvOk && up >= OTA_CONFIRM_MS) otaConfirm("running, BLE advertising");
#else
  if (up >= OTA_CONFIRM_MS) otaConfirm("running");
#endif
}

// A planned restart (photo size, settings) must not undo a firmware the phone already reached.
void otaBeforeRestart() {
  if (otaTrial && otaPhoneSeen) otaConfirm("restart after the phone connected");
}
