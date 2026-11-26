// ============================================================
// BATTERY — charge level for the app (status `bat` %, `bmv` mV; -1 / 0 = not fitted)
// ============================================================
// The AI-Thinker board has no free ADC pin (SD card, buttons and flash use them all, GPIO12 must
// stay low at boot), so two ways are supported:
//  1. A MAX17048 / MAX17043 fuel gauge on the camera's control bus (SCCB = I2C, GPIO26 SDA /
//     GPIO27 SCL, solder to the pull-up pads next to the camera connector), address 0x36. No pin
//     needed; it reports the state of charge itself. Found at boot by its CONFIG register (0x97..).
//  2. A voltage divider on BATTERY_ADC_PIN (config.h, -1 = none), e.g. GPIO33 once the red status
//     LED is removed. The % then comes from a Li-ion voltage curve (rough, sags under load).
// Read every BATTERY_READ_MS from the main loop.
// Under BATTERY_LOW_WIFI_PCT the hotspot (and so live view, Wi-Fi transfer, firmware update) is
// refused; under BATTERY_CRITICAL_PCT the red LED warns and standby comes after 5 s at most.

int batteryPct = -1;   // -1 = no gauge / no divider
int batteryMv  = 0;

#if !FEATURE_SIM
extern "C" {
int     SCCB_Install_Device(uint8_t slv_addr);   // esp32-camera (sccb-ng.c): add a device on the camera's bus
uint8_t SCCB_Read(uint8_t slv_addr, uint8_t reg);
}
#endif

static bool          gaugeFound = false;
static unsigned long batteryNextAt = 0;
#define GAUGE_ADDR 0x36

// Li-ion resting voltage -> % (typical curve), for the divider.
static int pctFromMv(int mv) {
  static const int16_t MV[]  = {3300, 3500, 3600, 3700, 3750, 3800, 3850, 3900, 4000, 4100, 4200};
  static const int8_t  PCT[] = {   0,    5,   10,   20,   30,   40,   50,   60,   75,   90,  100};
  if (mv <= MV[0]) return 0;
  for (int i = 1; i < 11; i++) {
    if (mv <= MV[i]) return PCT[i - 1] + (PCT[i] - PCT[i - 1]) * (mv - MV[i - 1]) / (MV[i] - MV[i - 1]);
  }
  return 100;
}

// Low-battery rules (only with a gauge or divider; batteryPct -1 = unknown = no limits).
bool batteryTooLowForWifi() { return batteryPct >= 0 && batteryPct < BATTERY_LOW_WIFI_PCT; }
bool batteryCritical()      { return batteryPct >= 0 && batteryPct < BATTERY_CRITICAL_PCT; }
static unsigned long batteryWarnAt = 0;

void batteryInit() {
#if !FEATURE_SIM
  if (cameraOK) {   // the bus exists once the camera driver runs
    SCCB_Install_Device(GAUGE_ADDR);
    uint8_t cfg = SCCB_Read(GAUGE_ADDR, 0x0C);   // CONFIG MSB = RCOMP, 0x97 after power-on
    uint8_t ver = SCCB_Read(GAUGE_ADDR, 0x08);   // VERSION MSB = 0x00
    gaugeFound = (cfg == 0x97 && ver == 0x00);   // a failed read gives garbage: insist on the reset value
    LOG.printf("Battery: fuel gauge %s (config 0x%02x)\n", gaugeFound ? "found" : "not fitted", cfg);
  }
#if BATTERY_ADC_PIN >= 0
  pinMode(BATTERY_ADC_PIN, INPUT);
  analogSetPinAttenuation(BATTERY_ADC_PIN, ADC_11db);
#endif
#endif
  batteryNextAt = millis() + 2000;
}

void batteryLoop() {
  // Critical: two short red blinks every 30 s (not while the self-timer uses the LED).
  if (batteryCritical() && !timerActive() && (long)(millis() - batteryWarnAt) >= 0) {
    batteryWarnAt = millis() + 30000UL;
    blinkStatusWarning(2, 60, 120);
  }
  if ((long)(millis() - batteryNextAt) < 0) return;
  batteryNextAt = millis() + BATTERY_READ_MS;
#if !FEATURE_SIM
  if (gaugeFound && cameraOK) {   // the bus goes away with the camera driver (no-PSRAM boards on Wi-Fi)
    uint8_t vh = SCCB_Read(GAUGE_ADDR, 0x02);   // VCELL MSB: 256 x 78.125 uV = 20 mV steps
    uint8_t soc = SCCB_Read(GAUGE_ADDR, 0x04);  // SOC MSB: whole percent
    batteryMv = vh * 20;
    batteryPct = soc > 100 ? 100 : soc;
    return;
  }
#if BATTERY_ADC_PIN >= 0
  // ADC2 pins (0, 2, 4, 12..15, 25..27) cannot be read while Wi-Fi runs: keep the last value.
  if (wifiOn && digitalPinToAnalogChannel(BATTERY_ADC_PIN) >= 10) return;
  uint32_t sum = 0;
  for (int i = 0; i < 8; i++) sum += analogReadMilliVolts(BATTERY_ADC_PIN);
  batteryMv = (int)(sum / 8 * BATTERY_DIVIDER_X100 / 100);
  batteryPct = pctFromMv(batteryMv);
#endif
#endif
}
