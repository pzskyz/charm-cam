// ============================================================
// WI-FI ON DEMAND — hotspot, captive portal, mDNS, idle timeout
//
// The hotspot is started/stopped by wifiStart()/wifiStop(). While it is
// on, the red status LED gives a short heartbeat every 3 s (the radio is
// the biggest battery drain, so it should be obvious when it is running).
// ============================================================

static DNSServer     dnsServer;
static unsigned long wifiLastActivity = 0;
static unsigned long wifiLastCheck    = 0;
static int           wifiLastStations = 0;
static bool          heartbeatLedOn   = false;

// Called by every HTTP route (except the status poll) to postpone the idle timeout.
void touchWifi() {
  wifiLastActivity = millis();
}

// Password in use by the running hotspot: the configured one, or a one-time
// random one when the app asked for the hotspot over BLE (wifiStartRandom).
// Bring the camera back after the hotspot freed its memory (no-PSRAM boards).
// Measured: the Wi-Fi driver leaves DRAM fragmented (largest free block ~43 KB, the VGA
// buffer needs ~61 KB), so the camera would only come back at a smaller size. A clean boot
// gives it the whole heap and the size the user chose. The app reconnects by itself.
static void wifiResumeCamera() {
#if !FEATURE_SIM
  if (!cameraSuspendedForWifi) return;
  LOG.println("Restarting to get the camera back at full size");
  restartAtMs = millis() + 300;
  if (restartAtMs == 0) restartAtMs = 1;
#endif
}

void wifiStart() {
  if (wifiOn) return;

  if (wifiPassNow.length() == 0) wifiPassNow = apPassword;
#if !FEATURE_SIM
  // Measured on a board without PSRAM: camera buffer + BLE leave too little DRAM
  // for the Wi-Fi driver (esp_wifi_init ESP_ERR_NO_MEM). The hotspot is only used
  // to download photos, so stop the camera while it runs; wifiStop() restarts it.
  if (!psramFound() && cameraOK) {
    LOG.printf("Wi-Fi: stopping the camera to free memory (heap %u, largest %u)\n",
               (unsigned)ESP.getFreeHeap(), (unsigned)ESP.getMaxAllocHeap());
    esp_camera_deinit();
    cameraOK = false;
    cameraSuspendedForWifi = true;
  }
#endif
  WiFi.mode(WIFI_AP);
  WiFi.setTxPower(WIFI_POWER_8_5dBm);  // lower power = less brownout risk
  bool ok = (wifiPassNow.length() == 0) ? WiFi.softAP(apSsid.c_str())
                                        : WiFi.softAP(apSsid.c_str(), wifiPassNow.c_str());
  if (!ok) {
    LOG.printf("Wi-Fi: softAP failed (heap %u, largest %u)\n", (unsigned)ESP.getFreeHeap(), (unsigned)ESP.getMaxAllocHeap());
    wifiPassNow = "";
    WiFi.mode(WIFI_OFF);
    wifiResumeCamera();
    blinkStatusWarning(3, 100, 100);
    return;
  }

  IPAddress ip = WiFi.softAPIP();
  server.begin();
#if FEATURE_CAPTIVE_PORTAL
  dnsServer.setErrorReplyCode(DNSReplyCode::NoError);
  dnsServer.start(53, "*", ip);
#endif
#if FEATURE_MDNS
  if (MDNS.begin(MDNS_HOSTNAME)) MDNS.addService("http", "tcp", 80);
#endif
  streamStart();   // live view on port 81 (boards with PSRAM)

  wifiOn           = true;
  wifiLastStations = 0;
  touchWifi();
  LOG.printf("Wi-Fi ON: %s — http://%s (or http://%s.local)\n",
                apSsid.c_str(), ip.toString().c_str(), MDNS_HOSTNAME);
}

// Start the hotspot with a fresh random 12-character password (only the app,
// which reads it over the bonded BLE link, learns it). No-op if already on.
void wifiStartRandom() {
  if (wifiOn) return;
  static const char alphabet[] = "abcdefghjkmnpqrstuvwxyz23456789";   // no look-alikes
  String pass;
  for (int i = 0; i < 12; i++) pass += alphabet[esp_random() % (sizeof(alphabet) - 1)];
  wifiPassNow = pass;
  wifiStart();
}

void wifiStop() {
  if (!wifiOn) return;
#if FEATURE_MDNS
  MDNS.end();
#endif
#if FEATURE_CAPTIVE_PORTAL
  dnsServer.stop();
#endif
  server.stop();
  streamStop();
  WiFi.softAPdisconnect(true);
  WiFi.mode(WIFI_OFF);
  wifiOn = false;
  wifiPassNow = "";
  heartbeatLedOn = false;
  digitalWrite(STATUS_LED_PIN, HIGH);   // LED off
  LOG.println("Wi-Fi OFF");
  wifiResumeCamera();
}

// Status LED: Wi-Fi on = 2 short blinks, Wi-Fi off = 1 long blink.
void wifiToggle() {
  if (wifiOn) {
    wifiStop();
    blinkStatusWarning(1, 400, 0);
  } else {
    if (batteryTooLowForWifi()) {   // battery.ino
      LOG.printf("Wi-Fi refused: battery %d %%\n", batteryPct);
      blinkStatusWarning(3, 100, 100);
      return;
    }
    wifiStart();
    if (wifiOn) blinkStatusWarning(2, 100, 120);
  }
}

// Call every loop(): serves clients, runs the DNS catch-all, drives the
// heartbeat LED and enforces the idle timeout.
void wifiLoop() {
  if (!wifiOn) return;

  server.handleClient();
#if FEATURE_CAPTIVE_PORTAL
  dnsServer.processNextRequest();
#endif

  unsigned long now = millis();

  // Heartbeat: 60 ms blink every 3 s
  bool want = (now % 3000UL) < 60UL;
  if (want != heartbeatLedOn) {
    heartbeatLedOn = want;
    digitalWrite(STATUS_LED_PIN, want ? LOW : HIGH);
  }

  if (now - wifiLastCheck < 1000UL) return;
  wifiLastCheck = now;

  int stations = WiFi.softAPgetStationNum();
  if (stations > wifiLastStations) touchWifi();   // someone just joined: full idle window
  wifiLastStations = stations;

  unsigned long limit = (stations > 0) ? WIFI_IDLE_TIMEOUT_MS : WIFI_NOCLIENT_TIMEOUT_MS;
  if (now - wifiLastActivity >= limit) {
    LOG.printf("Wi-Fi idle for %lu s (%d client(s)) — turning off\n",
                  (now - wifiLastActivity) / 1000UL, stations);
    wifiStop();
    blinkStatusWarning(1, 400, 0);
  }
}
