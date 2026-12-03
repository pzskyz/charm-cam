#ifndef SHUTTER_H
#define SHUTTER_H

#include <stdint.h>

// ============================================================
// THE ONE-BUTTON STATE MACHINE (used by controls.ino)
// Fed the shutter pin level and the time, it says what to do; no hardware, so it is tested on the
// host (tests/shutter_test.cpp).
//   down            : take the frame now (held until the release decides)
//   held 2 s        : drop the frame, 1 red tick; released now = flash on / off
//   held 4 s        : 2 red ticks; released now = next film
//   held 6 s        : open the pairing window (when pairMs > 0)
//   released before 2 s : a photo (save the held frame)
//   down while the self-timer counts: cancel it, the rest of that press does nothing
// ============================================================

enum : uint16_t {
  SH_GRAB       = 1 << 0,
  SH_CANCEL_TMR = 1 << 1,
  SH_DROP       = 1 << 2,
  SH_CUE1       = 1 << 3,
  SH_CUE2       = 1 << 4,
  SH_PAIR       = 1 << 5,
  SH_SAVE       = 1 << 6,
  SH_FLASH      = 1 << 7,
  SH_FILM       = 1 << 8,
};

struct ShutterFsm {
  unsigned long downAt = 0;   // 0 = button up
  uint8_t       level  = 0;   // 0 tap, 1 flash, 2 film, 3 pairing (done)
  bool          ignore = false;
};

inline uint16_t shutterStep(ShutterFsm& s, bool down, unsigned long now, bool timerActive,
                            unsigned long flashMs, unsigned long filmMs, unsigned long pairMs) {
  if (down) {
    if (s.downAt == 0) {
      s.downAt = now ? now : 1;
      s.level = 0;
      s.ignore = timerActive;
      return timerActive ? SH_CANCEL_TMR : SH_GRAB;
    }
    if (s.ignore) return 0;
    unsigned long held = now - s.downAt;
    uint8_t lvl = held >= filmMs ? 2 : held >= flashMs ? 1 : 0;
    if (pairMs && held >= pairMs) lvl = 3;
    uint16_t out = 0;
    while (s.level < lvl) {   // a slow loop (a long exposure) may jump a level: every step in order
      s.level++;
      out |= s.level == 1 ? (SH_DROP | SH_CUE1) : s.level == 2 ? SH_CUE2 : SH_PAIR;
    }
    return out;
  }
  if (s.downAt == 0) return 0;
  s.downAt = 0;
  if (s.ignore) return 0;
  switch (s.level) {
    case 0:  return SH_SAVE;
    case 1:  return SH_FLASH;
    case 2:  return SH_FILM;
    default: return 0;
  }
}

#endif
