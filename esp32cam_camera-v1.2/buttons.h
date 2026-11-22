#ifndef BUTTONS_H
#define BUTTONS_H

// ============================================================
// BUTTON HELPER — short / long / very-long press detection for
// active-LOW buttons (pin to GND, internal pull-up).
//
// Default mode (vlongMs == 0):
//   LONG  fires once, as soon as the button has been held for
//         LONG_PRESS_MS (immediate feedback, no need to release).
//   SHORT fires on release, but only if LONG did not fire and the
//         press lasted at least DEBOUNCE_MS.
//
// Three-level mode (vlongMs > 0):
//   VLONG fires once, as soon as the button has been held for vlongMs.
//   LONG  fires on release if the hold was >= LONG_PRESS_MS but
//         shorter than vlongMs (the caller can give a cue at
//         LONG_PRESS_MS so the user knows when they may release).
//   SHORT fires on release for holds < LONG_PRESS_MS.
// ============================================================

enum ButtonEvent : uint8_t { BTN_NONE = 0, BTN_SHORT, BTN_LONG, BTN_VLONG };

struct Button {
  uint8_t       pin;
  unsigned long downAt;     // 0 = not pressed
  bool          longFired;
  bool          vlongFired;
};

// Call every loop(). Returns at most one event per call.
inline ButtonEvent pollButton(Button& b, unsigned long now, unsigned long vlongMs = 0) {
  bool pressed = (digitalRead(b.pin) == LOW);

  if (pressed) {
    if (b.downAt == 0) {
      b.downAt = now ? now : 1;   // 0 is reserved for "not pressed"
      b.longFired = false;
      b.vlongFired = false;
      return BTN_NONE;
    }
    unsigned long held = now - b.downAt;
    if (vlongMs > 0) {
      if (!b.vlongFired && held >= vlongMs) { b.vlongFired = true; return BTN_VLONG; }
      return BTN_NONE;
    }
    if (!b.longFired && held >= LONG_PRESS_MS) { b.longFired = true; return BTN_LONG; }
    return BTN_NONE;
  }

  if (b.downAt == 0) return BTN_NONE;

  unsigned long held = now - b.downAt;
  bool consumed = b.longFired || b.vlongFired;
  b.downAt = 0;
  b.longFired = false;
  b.vlongFired = false;
  if (consumed || held < DEBOUNCE_MS) return BTN_NONE;
  if (vlongMs > 0 && held >= LONG_PRESS_MS) return BTN_LONG;
  return BTN_SHORT;
}

#endif
