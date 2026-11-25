// ============================================================
// CLOCK — wall time from the phone (the board has no RTC)
// ============================================================
// The app sends `time:<unix seconds>,<UTC offset in minutes>` on every connect. From then on
// photos carry DateTime / DateTimeOriginal / OffsetTimeOriginal in their EXIF. The clock survives
// standby; after a reset it is unknown until the phone connects again, and photos taken meanwhile
// have no date.
// The system clock is NOT set: settimeofday()/tzset() pull in more IRAM than this board has left
// (the link failed by 1.2 KB). The time is kept as an offset from millis() (64-bit, so the 49-day
// millis() wrap is followed) and turned into a date by hand: gmtime_r/strftime also overflowed IRAM.
// Card files keep no date.

static bool          clockSet = false;
static int           clockOffsetMin = 0;
static long long     clockLocalAtSync = 0;   // local seconds (UTC + offset) when the phone set the clock
static uint64_t      clockMsAtSync = 0;
static uint64_t      clockMsHigh = 0;        // millis() extended to 64 bits
static uint32_t      clockLastMs = 0;

static uint64_t clockMillis64() {
  uint32_t m = millis();
  if (m < clockLastMs) clockMsHigh += 0x100000000ULL;
  clockLastMs = m;
  return clockMsHigh + m;
}

// "1764079389,420" or "1764079389,-300"; digits only apart from the comma and one minus.
ActionResult actionSetClock(const String& arg) {
  int comma = arg.indexOf(',');
  if (comma <= 0 || comma > 11) return ACT_BAD;
  String secS = arg.substring(0, comma), offS = arg.substring(comma + 1);
  for (size_t i = 0; i < secS.length(); i++) if (secS[i] < '0' || secS[i] > '9') return ACT_BAD;
  if (offS.length() == 0 || offS.length() > 5) return ACT_BAD;
  for (size_t i = 0; i < offS.length(); i++) {
    if (i == 0 && offS[i] == '-') continue;
    if (offS[i] < '0' || offS[i] > '9') return ACT_BAD;
  }
  long long sec = atoll(secS.c_str());
  int off = offS.toInt();
  if (sec < 1700000000LL || off < -14 * 60 || off > 14 * 60) return ACT_BAD;   // before 2023 or not a real zone

  clockLocalAtSync = sec + (long long)off * 60;
  clockMsAtSync = clockMillis64();
  clockOffsetMin = off;
  if (!clockSet) LOG.printf("Clock set from the phone (UTC%+d min)\n", off);
  clockSet = true;
  return ACT_OK;
}

// Days since 1970-01-01 -> year, month, day (proleptic Gregorian; H. Hinnant's civil_from_days).
// Only called with dates after 2023, so the day count is never negative.
static void civilFromDays(long long z, int& y, int& m, int& d) {
  z += 719468;
  long long era = z / 146097;
  unsigned doe = (unsigned)(z - era * 146097);
  unsigned yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
  unsigned doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
  unsigned mp = (5 * doy + 2) / 153;
  d = (int)(doy - (153 * mp + 2) / 5 + 1);
  m = (int)(mp < 10 ? mp + 3 : mp - 9);
  y = (int)(yoe + era * 400 + (m <= 2));
}

// Local time for EXIF: dt "YYYY:MM:DD HH:MM:SS" (20 bytes), off "+HH:MM" (7 bytes). False if unknown.
bool clockStamp(char* dt, char* off) {
  if (!clockSet) return false;
  long long local = clockLocalAtSync + (long long)((clockMillis64() - clockMsAtSync) / 1000ULL);
  int y, mo, d;
  civilFromDays(local / 86400, y, mo, d);
  int s = (int)(local % 86400);
  snprintf(dt, 20, "%04d:%02d:%02d %02d:%02d:%02d", y, mo, d, s / 3600, s / 60 % 60, s % 60);
  int a = clockOffsetMin < 0 ? -clockOffsetMin : clockOffsetMin;
  snprintf(off, 7, "%c%02d:%02d", clockOffsetMin < 0 ? '-' : '+', a / 60, a % 60);
  return true;
}
