#ifndef ACTIONS_H
#define ACTIONS_H

// Result of a camera action. Shared by the physical buttons and the BLE
// command channel so both behave identically.
enum ActionResult : uint8_t {
  ACT_OK = 0,
  ACT_BLOCKED,   // refused by the current state (e.g. roll in progress)
  ACT_BAD,       // invalid argument
  ACT_FAIL       // attempted but failed (SD error, camera error, ...)
};

inline const char* actionResultName(ActionResult r) {
  switch (r) {
    case ACT_OK:      return "ok";
    case ACT_BLOCKED: return "blocked";
    case ACT_BAD:     return "bad";
    default:          return "fail";
  }
}

#endif
