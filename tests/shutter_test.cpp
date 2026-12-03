// Host-side test for esp32cam_camera-v1.2/shutter.h (no board needed).
//   g++ -std=c++17 -I esp32cam_camera-v1.2 -o /tmp/shutter_test tests/shutter_test.cpp && /tmp/shutter_test
#include <cstdio>
#include "shutter.h"

static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

static const unsigned long FL = 2000, FI = 4000, PA = 6000;
static uint16_t step(ShutterFsm& s, bool down, unsigned long t, bool tmr = false, unsigned long pair = PA) {
  return shutterStep(s, down, t, tmr, FL, FI, pair);
}

int main() {
  { // a tap: grab on the way down, save on the way up, nothing in between
    ShutterFsm s;
    CHECK(step(s, true, 1000) == SH_GRAB);
    CHECK(step(s, true, 1300) == 0);
    CHECK(step(s, false, 1400) == SH_SAVE);
    CHECK(step(s, false, 1500) == 0);
  }
  { // 1.99 s is still a tap
    ShutterFsm s;
    step(s, true, 1000);
    CHECK(step(s, true, 2999) == 0);
    CHECK(step(s, false, 2999) == SH_SAVE);
  }
  { // hold 2 s: the frame is dropped once, released = flash
    ShutterFsm s;
    step(s, true, 1000);
    CHECK(step(s, true, 3000) == (SH_DROP | SH_CUE1));
    CHECK(step(s, true, 3500) == 0);
    CHECK(step(s, false, 3600) == SH_FLASH);
  }
  { // hold 4 s: next film
    ShutterFsm s;
    step(s, true, 1000);
    step(s, true, 3000);
    CHECK(step(s, true, 5000) == SH_CUE2);
    CHECK(step(s, false, 5100) == SH_FILM);
  }
  { // hold 6 s: pairing, the release does nothing more
    ShutterFsm s;
    step(s, true, 1000);
    step(s, true, 3000);
    step(s, true, 5000);
    CHECK(step(s, true, 7000) == SH_PAIR);
    CHECK(step(s, true, 9000) == 0);
    CHECK(step(s, false, 9100) == 0);
  }
  { // a slow loop jumps straight past 4 s: every step still comes, in one go
    ShutterFsm s;
    step(s, true, 1000);
    CHECK(step(s, true, 5500) == (SH_DROP | SH_CUE1 | SH_CUE2));
    CHECK(step(s, false, 5600) == SH_FILM);
  }
  { // no BLE: no pairing level, a 7 s hold is still "next film"
    ShutterFsm s;
    step(s, true, 1000, false, 0);
    step(s, true, 8000, false, 0);
    CHECK(step(s, false, 8100, false, 0) == SH_FILM);
  }
  { // during the self-timer a press only cancels it, however long it lasts
    ShutterFsm s;
    CHECK(step(s, true, 1000, true) == SH_CANCEL_TMR);
    CHECK(step(s, true, 8000, false) == 0);
    CHECK(step(s, false, 8100, false) == 0);
    CHECK(step(s, true, 9000) == SH_GRAB);   // the next press is a normal one
  }
  { // millis() == 0 at the press still counts as down
    ShutterFsm s;
    CHECK(step(s, true, 0) == SH_GRAB);
    CHECK(s.downAt != 0);
    CHECK(step(s, false, 200) == SH_SAVE);
  }
  { // millis() wrapping during a hold
    ShutterFsm s;
    unsigned long t0 = (unsigned long)-1000;
    step(s, true, t0);
    CHECK(step(s, true, t0 + 2500) == (SH_DROP | SH_CUE1));
    CHECK(step(s, false, t0 + 2600) == SH_FLASH);
  }
  printf(fails ? "%d FAILED\n" : "all shutter tests passed\n", fails);
  return fails ? 1 : 0;
}
