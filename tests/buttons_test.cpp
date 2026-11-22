// Host-side test for esp32cam_camera-v1.2/buttons.h (no board needed).
//   g++ -I esp32cam_camera-v1.2 -o /tmp/buttons_test tests/buttons_test.cpp && /tmp/buttons_test
#include <cstdio>
#include <cstdint>
#define LOW 0
#define HIGH 1
#define DEBOUNCE_MS 50
#define LONG_PRESS_MS 2000
static int level = HIGH;
int digitalRead(uint8_t) { return level; }
#include "buttons.h"

static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

struct Counts { int shortN, longN, vlongN; };

// Hold the button for `dur` ms starting at t0, then release and poll a bit more.
static Counts press(Button& b, unsigned long t0, unsigned long dur, unsigned long vlongMs = 0) {
  Counts c = {0, 0, 0};
  auto tally = [&](ButtonEvent e) { c.shortN += e == BTN_SHORT; c.longN += e == BTN_LONG; c.vlongN += e == BTN_VLONG; };
  level = LOW;
  for (unsigned long t = t0; t < t0 + dur; t += 10) tally(pollButton(b, t, vlongMs));
  level = HIGH;
  for (unsigned long t = t0 + dur; t < t0 + dur + 100; t += 10) tally(pollButton(b, t, vlongMs));
  return c;
}

int main() {
  Button b = {0, 0, false, false};
  Counts c;

  // ---- two-level mode (vlongMs == 0): LONG fires while held ----
  c = press(b, 1000, 20);    CHECK(c.shortN == 0 && c.longN == 0);            // bounce
  c = press(b, 2000, 300);   CHECK(c.shortN == 1 && c.longN == 0);            // short
  c = press(b, 3000, 1990);  CHECK(c.shortN == 1 && c.longN == 0);            // just under long
  c = press(b, 6000, 2500);  CHECK(c.shortN == 0 && c.longN == 1);            // long once, no short on release
  c = press(b, 10000, 5000); CHECK(c.shortN == 0 && c.longN == 1);            // very long still once
  c = press(b, 20000, 300);  CHECK(c.shortN == 1 && c.longN == 0);            // recovers
  Button z = {0, 0, false, false};
  c = press(z, 0, 300);      CHECK(c.shortN == 1 && c.longN == 0);            // press starting at t=0

  // ---- three-level mode (vlongMs = 6000) ----
  const unsigned long V = 6000;
  Button w = {0, 0, false, false};
  c = press(w, 1000, 20, V);    CHECK(c.shortN == 0 && c.longN == 0 && c.vlongN == 0);  // bounce
  c = press(w, 2000, 300, V);   CHECK(c.shortN == 1 && c.longN == 0 && c.vlongN == 0);  // short
  c = press(w, 3000, 1990, V);  CHECK(c.shortN == 1 && c.longN == 0 && c.vlongN == 0);  // just under long
  c = press(w, 6000, 2500, V);  CHECK(c.shortN == 0 && c.longN == 1 && c.vlongN == 0);  // long = on RELEASE
  c = press(w, 10000, 5990, V); CHECK(c.shortN == 0 && c.longN == 1 && c.vlongN == 0);  // just under vlong
  c = press(w, 20000, 6500, V); CHECK(c.shortN == 0 && c.longN == 0 && c.vlongN == 1);  // vlong once, nothing on release
  c = press(w, 30000, 12000, V);CHECK(c.shortN == 0 && c.longN == 0 && c.vlongN == 1);  // still once
  c = press(w, 50000, 300, V);  CHECK(c.shortN == 1);                                   // recovers

  // LONG must not fire while the button is still held in three-level mode
  Button h = {0, 0, false, false};
  level = LOW; int early = 0;
  for (unsigned long t = 0; t < 4000; t += 10) early += pollButton(h, t, V) != BTN_NONE;
  CHECK(early == 0);
  level = HIGH;

  printf(fails ? "FAILED\n" : "all button tests passed\n");
  return fails;
}
