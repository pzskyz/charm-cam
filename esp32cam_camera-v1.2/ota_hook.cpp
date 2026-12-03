// Overrides the weak hook of the Arduino core (esp32-hal-misc.c): the new firmware is not accepted
// at boot; otaguard.ino confirms it once it has proven itself.
extern "C" bool verifyRollbackLater() { return true; }
