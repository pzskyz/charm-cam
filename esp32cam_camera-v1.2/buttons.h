#ifndef BUTTONS_H
#define BUTTONS_H

// ============================================================
// BUTTON HELPER — short / long press detection for active-LOW
// buttons (pin to GND, internal pull-up).
//
//   LONG  fires once, as soon as the button has been held for
//         LONG_PRESS_MS (immediate feedback, no need to release).
//   SHORT fires on release, but only if LONG did not fire and the
//         press lasted at least DEBOUNCE_MS.
// ============================================================

enum ButtonEvent : uint8_t { BTN_NONE = 0, BTN_SHORT, BTN_LONG };

struct Button {
  uint8_t       pin;
  unsigned long downAt;     // 0 = not pressed
  bool          longFired;
};

// Call every loop(). Returns at most one event per call.
inline ButtonEvent pollButton(Button& b, unsigned long now) {
  bool pressed = (digitalRead(b.pin) == LOW);

  if (pressed) {
    if (b.downAt == 0) {
      b.downAt = now ? now : 1;   // 0 is reserved for "not pressed"
      b.longFired = false;
      return BTN_NONE;
    }
    if (!b.longFired && now - b.downAt >= LONG_PRESS_MS) {
      b.longFired = true;
      return BTN_LONG;
    }
    return BTN_NONE;
  }

  if (b.downAt == 0) return BTN_NONE;

  unsigned long held = now - b.downAt;
  bool wasLong = b.longFired;
  b.downAt = 0;
  b.longFired = false;
  if (wasLong || held < DEBOUNCE_MS) return BTN_NONE;
  return BTN_SHORT;
}

#endif
