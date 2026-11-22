#ifndef FILMS_H
#define FILMS_H

// ============================================================
// FILM PRESETS
//
// FILM_DEFAULTS below are the factory presets. At boot the firmware
// loads the *active* table (filmParams[], defined in the main sketch)
// from NVS; if nothing is stored (or the layout changed) it falls back
// to these defaults. Editing a preset at runtime (future BLE/app) only
// touches the active table, so "reset to factory" is always possible.
//
// The look is baked by the OV2640 ISP before JPEG encoding, so applying
// a preset costs the ESP32 nothing per frame.
//
// Ranges: brightness/saturation/contrast -2..2
// effect: 0=none 1=negative 2=grayscale 3=red 4=green 5=blue 6=sepia
//
// The web UI only keeps display data (name, description, swatch)
// and refers to films by id.
// ============================================================

struct FilmParams {
  int8_t brightness;
  int8_t saturation;
  int8_t contrast;
  int8_t effect;
};

struct FilmPreset {
  const char* id;
  FilmParams  params;
};

static const FilmPreset FILM_DEFAULTS[] = {
  // id          {bri sat con eff}
  { "natural",  {  1,  0,  0,  0 } },
  { "kodak",    {  1,  2,  1,  6 } },
  { "ilford",   {  0, -2,  2,  2 } },
  { "velvia",   {  0,  2,  2,  0 } },
  { "faded",    {  2, -1, -1,  6 } },
  { "cyano",    {  0,  1,  1,  5 } },
  { "redscale", {  0,  2,  1,  3 } },
  { "xpro",     { -1,  2,  2,  4 } },
};
static const int FILM_COUNT = sizeof(FILM_DEFAULTS) / sizeof(FILM_DEFAULTS[0]);

// Preset used in digital mode and as fallback for unknown ids
#define DEFAULT_FILM_ID "natural"

#endif
