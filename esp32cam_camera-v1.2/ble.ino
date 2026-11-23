// ============================================================
// BLUETOOTH LE — control channel (NimBLE)
//
// Threading: NimBLE callbacks run in the BLE host task, so they never touch
// camera / SD / NVS / Strings. Writes are copied into a queue and executed
// by bleLoop() in the main loop; characteristic values are (re)published
// from the main loop too, so reads in the host task only see a snapshot.
//
// Every characteristic requires an encrypted link, and a connection is only
// "trusted" (its commands are executed) once it is encrypted AND bonded. A new
// bond created while the pairing window is closed is deleted again and the
// peer is disconnected (see BleServerCb::onAuthenticationComplete). The bond
// check happens after encryption, not at connect time, because a bonded
// phone may still present a random (RPA) address when it connects.
// Protocol: docs/ble-protocol.md
// ============================================================

#if FEATURE_BLE

#define BLE_SVC_UUID     "7f1d0001-6e3c-4a5b-9a64-0c8a1f3d2e10"
#define BLE_STATUS_UUID  "7f1d0002-6e3c-4a5b-9a64-0c8a1f3d2e10"   // read, notify: JSON
#define BLE_CMD_UUID     "7f1d0003-6e3c-4a5b-9a64-0c8a1f3d2e10"   // write: text command
#define BLE_FILMS_UUID   "7f1d0004-6e3c-4a5b-9a64-0c8a1f3d2e10"   // read: "id,id,..."
#define BLE_PRESETS_UUID "7f1d0005-6e3c-4a5b-9a64-0c8a1f3d2e10"   // read/write: 4 x int8 per film
#define BLE_WIFI_UUID    "7f1d0006-6e3c-4a5b-9a64-0c8a1f3d2e10"   // read: JSON {"ssid","pass"}

#define BLE_MSG_MAX 256
static_assert(FILM_COUNT * 8 <= BLE_MSG_MAX, "preset table must fit one queue message");

enum BleMsgKind : uint8_t { BLE_MSG_CMD = 0, BLE_MSG_PRESETS = 1 };
struct BleMsg {
  uint8_t kind;
  uint16_t len;
  uint8_t data[BLE_MSG_MAX];
};

static NimBLEServer*         bleServer    = nullptr;
static NimBLECharacteristic* bleStatusChr = nullptr;
static NimBLECharacteristic* bleCmdChr    = nullptr;
static NimBLECharacteristic* blePresetChr = nullptr;
static NimBLECharacteristic* bleWifiChr   = nullptr;
static QueueHandle_t         bleQueue     = nullptr;

// Shared with the host task (single-word, written by one side only)
static volatile unsigned long bleWindowUntil = 0;     // 0 = pairing window closed
static volatile uint16_t      bleMtu         = 23;
static volatile bool          bleBondedEvent = false; // set when a bond completes
static volatile uint32_t      bleTrustedMask = 0;     // bit n = connection handle n is trusted
static volatile int           bleKnownBonds  = 0;     // bonds we know about (legitimately created)

// Main-loop state
static String        bleLastResult = "ok";
static String        bleLastStatus;
static String        bleLastWifi;
static int8_t        bleLastPresets[FILM_COUNT * 8];
static bool          blePresetsPublished = false;
static unsigned long bleLastTick = 0;

static bool pairingWindowOpen() {
  unsigned long until = bleWindowUntil;
  return until != 0 && (long)(until - millis()) > 0;
}

// ---- host-task callbacks (no camera/SD/NVS access here) --------

static inline uint32_t bleHandleBit(uint16_t h) { return h < 32 ? (1UL << h) : 0; }

class BleServerCb : public NimBLEServerCallbacks {
  void onDisconnect(NimBLEServer*, NimBLEConnInfo& ci, int) override {
    bleTrustedMask &= ~bleHandleBit(ci.getConnHandle());
    bleMtu = 23;
  }
  void onMTUChange(uint16_t mtu, NimBLEConnInfo&) override { bleMtu = mtu; }
  void onAuthenticationComplete(NimBLEConnInfo& ci) override {
    // No session without a stored bond (bonding failed or was refused).
    if (!ci.isEncrypted() || !ci.isBonded()) { bleServer->disconnect(ci); return; }

    if (NimBLEDevice::getNumBonds() > bleKnownBonds) {
      // This link just created a NEW bond.
      if (!pairingWindowOpen()) {
        NimBLEDevice::deleteBond(ci.getIdAddress());   // stranger: forget and drop
        bleServer->disconnect(ci);
        return;
      }
      bleKnownBonds  = NimBLEDevice::getNumBonds();
      bleWindowUntil = 0;           // one bond per window
      bleBondedEvent = true;
    }
    bleTrustedMask |= bleHandleBit(ci.getConnHandle());
  }
};

class BleWriteCb : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c, NimBLEConnInfo& ci) override {
    if (!(bleTrustedMask & bleHandleBit(ci.getConnHandle()))) return;   // untrusted link
    const NimBLEAttValue& v = c->getValue();
    BleMsg m;
    m.kind = (c == blePresetChr) ? BLE_MSG_PRESETS : BLE_MSG_CMD;
    size_t n = v.size();
    if (n > BLE_MSG_MAX) n = BLE_MSG_MAX;
    m.len = (uint16_t)n;
    memcpy(m.data, v.data(), n);
    xQueueSend(bleQueue, &m, 0);   // dropped if the queue is full
  }
};

// ---- publishing (main loop) -----------------------------------

static void bleBuildStatus(String& out) {
  char b[320];
  snprintf(b, sizeof(b),
    "{\"v\":2,\"film\":\"%s\",\"mode\":\"%s\",\"fr\":%d,\"tot\":%d,\"dev\":%s,"
    "\"flash\":%s,\"flat\":%s,\"wifi\":%s,\"pair\":%s,\"bonds\":%d,\"sz\":\"%s\",\"szm\":\"%s\",\"res\":\"%s\"}",
    digitalMode ? digitalFilm.c_str() : rollFilm.c_str(),
    digitalMode ? "digital" : "analog",
    digitalMode ? photoCount : rollFrames,
    digitalMode ? 0 : ROLL_SIZE,
    (!digitalMode && rollDeveloped) ? "true" : "false",
    flashEnabled ? "true" : "false",
    flatMode ? "true" : "false",
    wifiOn ? "true" : "false",
    pairingWindowOpen() ? "true" : "false",
    NimBLEDevice::getNumBonds(),
    PHOTO_SIZE_ID[photoSizeActive],
    PHOTO_SIZE_ID[photoSizeMax()],
    bleLastResult.c_str());
  out = b;
}

static void blePublishStatus() {
  String s;
  bleBuildStatus(s);
  if (s == bleLastStatus) return;
  bleLastStatus = s;
  bool connected = bleServer->getConnectedCount() > 0;
  // Notify the full JSON only if the negotiated MTU can carry it; otherwise
  // send a short hint and let the app read the characteristic.
  if (connected && (size_t)(bleMtu - 3) < s.length()) {
    static const uint8_t hint[] = "{\"u\":1}";
    bleStatusChr->notify(hint, sizeof(hint) - 1);
    bleStatusChr->setValue((const uint8_t*)s.c_str(), s.length());
  } else {
    bleStatusChr->setValue((const uint8_t*)s.c_str(), s.length());
    if (connected) bleStatusChr->notify();
  }
}

static void blePublishWifi() {
  // Credentials are only exposed while a trusted (bonded) phone is connected.
  String j = (wifiOn && bleTrustedMask != 0) ? ("{\"ssid\":\"" + apSsid + "\",\"pass\":\"" + wifiPassNow + "\"}")
                    : String("{}");
  if (j == bleLastWifi) return;
  bleLastWifi = j;
  bleWifiChr->setValue((const uint8_t*)j.c_str(), j.length());
}

static void blePublishPresets() {
  if (blePresetsPublished && memcmp(bleLastPresets, filmParams, sizeof(filmParams)) == 0) return;
  memcpy(bleLastPresets, filmParams, sizeof(filmParams));
  blePresetsPublished = true;
  blePresetChr->setValue((const uint8_t*)filmParams, sizeof(filmParams));
}

// ---- command handling (main loop) -----------------------------

static ActionResult bleApplyPresets(const uint8_t* d, size_t n) {
  if (n != sizeof(filmParams)) return ACT_BAD;
  for (int i = 0; i < FILM_COUNT; i++) {
    const int8_t* p = (const int8_t*)d + i * 8;
    int8_t bri = p[0], sat = p[1], con = p[2], eff = p[3], wb = p[4], ae = p[5], gain = p[6];
    if (bri < -2 || bri > 2 || sat < -2 || sat > 2 || con < -2 || con > 2 ||
        eff < 0 || eff > 6 || wb < 0 || wb > 4 || ae < -2 || ae > 2 || gain < -1 || gain > 6) return ACT_BAD;
  }
  memcpy(filmParams, d, sizeof(filmParams));
  for (int i = 0; i < FILM_COUNT; i++) filmParams[i].reserved = 0;
  saveFilmParams();
  applyCurrentFilmLook();
  LOG.println("BLE: film presets updated");
  return ACT_OK;
}

static ActionResult bleRunCommand(const String& c) {
  LOG.printf("BLE command: %s\n", c.c_str());
  if (c == "cap")  return actionCapture();
  if (c == "dev")  return actionDevelop();
  if (c == "film:next") return actionNextFilm();
  if (c.startsWith("film:"))  return actionSetFilm(c.substring(5));
  if (c == "mode:digital") return actionSetMode(true);
  if (c == "mode:analog")  return actionSetMode(false);
  if (c == "flash:1") return actionSetFlash(true);
  if (c == "flash:0") return actionSetFlash(false);
  if (c.startsWith("size:")) return actionSetSize(c.substring(5));
  if (c == "flat:1") return actionSetFlat(true);
  if (c == "flat:0") return actionSetFlat(false);
  if (c == "wifi:1") {
    bool wasOn = wifiOn;
    wifiStartRandom();
    if (!wifiOn) return ACT_FAIL;
    if (!wasOn) blinkStatusWarning(2, 100, 120);
    return ACT_OK;
  }
  if (c == "wifi:0") {
    if (wifiOn) { wifiStop(); blinkStatusWarning(1, 400, 0); }
    return ACT_OK;
  }
  if (c == "presets:reset") {
    resetFilmParams();
    saveFilmParams();
    applyCurrentFilmLook();
    return ACT_OK;
  }
  if (c == "pair:clear") {
    NimBLEDevice::deleteAllBonds();
    bleKnownBonds = 0;
    bleTrustedMask = 0;
    // Drop current clients: their bond is gone, they must pair again.
    for (int i = bleServer->getConnectedCount() - 1; i >= 0; i--) {
      bleServer->disconnect(bleServer->getPeerInfo(i));
    }
    return ACT_OK;
  }
  return ACT_BAD;
}

// ---- public API -----------------------------------------------

// Open the pairing window (new phones may bond for BLE_PAIR_WINDOW_MS).
void blePairOpen() {
  bleWindowUntil = millis() + BLE_PAIR_WINDOW_MS;
  if (bleWindowUntil == 0) bleWindowUntil = 1;
  LOG.printf("BLE: pairing window open for %lu s\n", BLE_PAIR_WINDOW_MS / 1000UL);
  blinkStatusWarning(5, 60, 60);
}

void bleInit() {
  bleQueue = xQueueCreate(8, sizeof(BleMsg));

  NimBLEDevice::init(BLE_DEVICE_NAME);
  NimBLEDevice::setSecurityAuth(true, false, true);              // bonding, no MITM, secure connections
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_NO_INPUT_OUTPUT);     // "just works"

  bleKnownBonds = NimBLEDevice::getNumBonds();
  bleServer = NimBLEDevice::createServer();
  bleServer->setCallbacks(new BleServerCb());
  bleServer->advertiseOnDisconnect(true);

  NimBLEService* svc = bleServer->createService(BLE_SVC_UUID);
  const uint32_t R = NIMBLE_PROPERTY::READ  | NIMBLE_PROPERTY::READ_ENC;
  const uint32_t W = NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_ENC;

  bleStatusChr = svc->createCharacteristic(BLE_STATUS_UUID, R | NIMBLE_PROPERTY::NOTIFY);
  bleCmdChr    = svc->createCharacteristic(BLE_CMD_UUID, W);
  NimBLECharacteristic* filmsChr = svc->createCharacteristic(BLE_FILMS_UUID, R);
  blePresetChr = svc->createCharacteristic(BLE_PRESETS_UUID, R | W);
  bleWifiChr   = svc->createCharacteristic(BLE_WIFI_UUID, R);

  BleWriteCb* writeCb = new BleWriteCb();
  bleCmdChr->setCallbacks(writeCb);
  blePresetChr->setCallbacks(writeCb);

  String ids;
  for (int i = 0; i < FILM_COUNT; i++) { if (i) ids += ","; ids += FILM_DEFAULTS[i].id; }
  filmsChr->setValue((const uint8_t*)ids.c_str(), ids.length());

  bleServer->start();

  NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
  // Flags (3 B) + 128-bit UUID (18 B) + name (11 B) do not fit one 31-byte
  // packet: the UUID goes into the advertisement, the name into the scan response.
  NimBLEAdvertisementData advData, scanData;
  advData.setFlags(BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP);
  advData.addServiceUUID(BLE_SVC_UUID);
  scanData.setName(BLE_DEVICE_NAME);
  adv->setAdvertisementData(advData);
  adv->setScanResponseData(scanData);
  adv->enableScanResponse(true);
  uint16_t units = (uint16_t)((BLE_ADV_INTERVAL_MS * 1000UL) / 625UL);   // 0.625 ms units
  adv->setMinInterval(units);
  adv->setMaxInterval(units);
  bool advOk = adv->start();
  if (!advOk) LOG.println("BLE: advertising FAILED to start");

#if BLE_PAIR_AT_BOOT
  bleWindowUntil = millis() + BLE_PAIR_WINDOW_MS;
#endif
  blePublishPresets();
  blePublishWifi();
  blePublishStatus();
  LOG.printf("BLE: advertising=%d as %s, %d bond(s)\n", advOk, BLE_DEVICE_NAME, NimBLEDevice::getNumBonds());
}

// Call every loop(): runs queued commands and keeps the published values fresh.
void bleLoop() {
  if (!bleQueue) return;

  BleMsg m;
  while (xQueueReceive(bleQueue, &m, 0) == pdTRUE) {
    ActionResult r;
    if (m.kind == BLE_MSG_PRESETS) {
      r = bleApplyPresets(m.data, m.len);
    } else {
      String cmd;
      for (uint16_t i = 0; i < m.len; i++) cmd += (char)m.data[i];
      cmd.trim();
      r = bleRunCommand(cmd);
    }
    bleLastResult = actionResultName(r);
  }

  if (bleBondedEvent) {
    bleBondedEvent = false;
    LOG.println("BLE: new bond stored");
    blinkFlashFast(2, 120, 120);
  }
  if (bleWindowUntil != 0 && !pairingWindowOpen()) {
    bleWindowUntil = 0;
    LOG.println("BLE: pairing window closed");
  }

  unsigned long now = millis();
  if (now - bleLastTick < 200UL) return;
  bleLastTick = now;
  blePublishPresets();
  blePublishWifi();
  blePublishStatus();
}

#endif  // FEATURE_BLE
