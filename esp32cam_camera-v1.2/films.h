#ifndef FILMS_H
#define FILMS_H

// ============================================================
// FILM PRESETS — single source of truth for film looks.
// The look is baked by the OV2640 ISP before JPEG encoding,
// so applying a preset costs the ESP32 nothing per frame.
//
// Ranges: brightness/saturation/contrast -2..2
// effect: 0=none 1=negative 2=grayscale 3=red 4=green 5=blue 6=sepia
//
// The web UI only keeps display data (name, description, swatch)
// and refers to films by id.
// ============================================================

struct FilmPreset {
  const char* id;
  int8_t brightness;
  int8_t saturation;
  int8_t contrast;
  int8_t effect;
};

static const FilmPreset FILMS[] = {
  // id          bri sat con eff
  { "natural",    1,  0,  0,  0 },
  { "kodak",      1,  2,  1,  6 },
  { "ilford",     0, -2,  2,  2 },
  { "velvia",     0,  2,  2,  0 },
  { "faded",      2, -1, -1,  6 },
  { "cyano",      0,  1,  1,  5 },
  { "redscale",   0,  2,  1,  3 },
  { "xpro",      -1,  2,  2,  4 },
};
static const int FILM_COUNT = sizeof(FILMS) / sizeof(FILMS[0]);

// Preset used in digital mode and as fallback for unknown ids
#define DEFAULT_FILM_ID "natural"

#endif
