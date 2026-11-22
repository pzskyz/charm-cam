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
// Ranges (OV2640 ISP, all baked before JPEG encoding):
//   brightness / saturation / contrast : -2..2
//   effect : 0=none 1=negative 2=grayscale 3=red 4=green 5=blue 6=sepia
//            (the colour effects are monochrome tints, not colour grades)
//   wb     : white-balance preset 0=auto 1=sunny 2=cloudy(warm) 3=office 4=home(cool)
//   ae     : exposure compensation -2..2
//   gain   : AGC gain ceiling 0..6 (2x..128x; higher = brighter in the dark, grainier),
//            -1 = leave at the sensor's boot default
//   reserved is always 0 (room for future parameters, keeps the table 8 B/film)
//
// The web UI only keeps display data (name, description, swatch)
// and refers to films by id. The phone app adds its own "develop" look
// (grain, vignette, tone curve ...) per film id on top of these.
// ============================================================

struct FilmParams {
  int8_t brightness;
  int8_t saturation;
  int8_t contrast;
  int8_t effect;
  int8_t wb;
  int8_t ae;
  int8_t gain;
  int8_t reserved;
};
static_assert(sizeof(FilmParams) == 8, "BLE presets characteristic uses 8 bytes per film");

struct FilmPreset {
  const char* id;
  FilmParams  params;
};

static const FilmPreset FILM_DEFAULTS[] = {
  // id           bri sat con eff wb ae gain res
  { "natural",   {  1,  0,  0,  0, 0,  0, -1, 0 } },
  { "kodak",     {  1,  2,  1,  6, 0,  0, -1, 0 } },
  { "ilford",    {  0, -2,  2,  2, 0,  0, -1, 0 } },
  { "velvia",    {  0,  2,  2,  0, 0,  0, -1, 0 } },
  { "faded",     {  2, -1, -1,  6, 0,  0, -1, 0 } },
  { "cyano",     {  0,  1,  1,  5, 0,  0, -1, 0 } },
  { "redscale",  {  0,  2,  1,  3, 0,  0, -1, 0 } },
  { "xpro",      { -1,  2,  2,  4, 0,  0, -1, 0 } },
  // colour
  { "portra",    {  1, -1, -1,  0, 2,  1, -1, 0 } },   // soft, warm, pastel
  { "ektar",     {  0,  2,  1,  0, 2,  0, -1, 0 } },   // punchy, warm
  { "fuji",      {  0,  1,  0,  0, 4,  0, -1, 0 } },   // cool, clean
  { "cinestill", {  0,  1,  1,  0, 4, -1,  4, 0 } },   // cool night look, grainy
  { "golden",    {  1,  1,  0,  0, 2,  1, -1, 0 } },   // golden hour
  { "chrome",    {  0, -1,  0,  0, 4,  0, -1, 0 } },   // flat and cool
  { "lomo",      { -1,  2,  2,  0, 3, -1, -1, 0 } },   // crushed, saturated
  { "bleach",    {  0, -2,  2,  0, 0,  0, -1, 0 } },   // bleach bypass
  { "astia",     {  2,  0, -2,  0, 2,  2, -1, 0 } },   // hazy, bright
  { "polaroid",  {  1,  1, -1,  0, 2,  1, -1, 0 } },   // warm instant film
  // black & white / toned
  { "hp5",       {  0, -2,  0,  2, 0,  0, -1, 0 } },   // soft grey
  { "trix",      { -1, -2,  2,  2, 0, -1,  4, 0 } },   // contrasty, grainy
  { "noir",      { -2, -2,  2,  2, 0, -2, -1, 0 } },   // deep blacks
  { "highkey",   {  2, -2, -1,  2, 0,  1, -1, 0 } },   // bright, airy
  { "sepia",     {  0,  0,  1,  6, 0,  0, -1, 0 } },   // classic sepia
  { "sepiasoft", {  1, -1, -1,  6, 2,  1, -1, 0 } },   // faded old print
};
static const int FILM_COUNT = sizeof(FILM_DEFAULTS) / sizeof(FILM_DEFAULTS[0]);

// Preset used in digital mode and as fallback for unknown ids
#define DEFAULT_FILM_ID "natural"

#endif
