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

void wifiStart() {
  if (wifiOn) return;

  WiFi.mode(WIFI_AP);
  WiFi.setTxPower(WIFI_POWER_8_5dBm);  // lower power = less brownout risk
  bool ok = (apPassword.length() == 0) ? WiFi.softAP(apSsid.c_str())
                                       : WiFi.softAP(apSsid.c_str(), apPassword.c_str());
  if (!ok) {
    Serial.println("Wi-Fi: softAP failed");
    WiFi.mode(WIFI_OFF);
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

  wifiOn           = true;
  wifiLastStations = 0;
  touchWifi();
  Serial.printf("Wi-Fi ON: %s — http://%s (or http://%s.local)\n",
                apSsid.c_str(), ip.toString().c_str(), MDNS_HOSTNAME);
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
  WiFi.softAPdisconnect(true);
  WiFi.mode(WIFI_OFF);
  wifiOn = false;
  heartbeatLedOn = false;
  digitalWrite(STATUS_LED_PIN, HIGH);   // LED off
  Serial.println("Wi-Fi OFF");
}

// Status LED: Wi-Fi on = 2 short blinks, Wi-Fi off = 1 long blink.
void wifiToggle() {
  if (wifiOn) {
    wifiStop();
    blinkStatusWarning(1, 400, 0);
  } else {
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
    Serial.printf("Wi-Fi idle for %lu s (%d client(s)) — turning off\n",
                  (now - wifiLastActivity) / 1000UL, stations);
    wifiStop();
    blinkStatusWarning(1, 400, 0);
  }
}
