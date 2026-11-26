import 'film_look.dart';

// Develop recipes, one per film id (see films_data.dart). They are hand-tuned
// impressions of the real stocks, not measurements.

const _z = Band();

/// Convenience: bands in order red, orange, yellow, green, aqua, blue, purple, magenta.
List<Band> _b(List<List<double>> l) => [
      for (var i = 0; i < 8; i++) i < l.length ? Band(l[i][0], l[i][1], l.length > i && l[i].length > 2 ? l[i][2] : 0) : _z
    ];


final Map<String, FilmLook> defaultLooks = {
  'natural': const FilmLook(vibrance: 0.10, contrast: 0.05),

  // ---- Kodak -------------------------------------------------
  // Gold 200: warm, golden, saturated reds and yellows, yellowish greens
  'kodak': FilmLook(
    temp: 0.30, tint: 0.05, contrast: 0.22, saturation: 0.12, shadows: 0.10, fade: 0.05,
    bands: _b([[0, .25], [-.05, .20], [0, .25], [-.18, -.05], [0, -.10], [.05, -.15], [0, 0], [0, .10]]),
    highlightTint: 0xFFC070, highlightAmt: 0.30, shadowTint: 0x4A3B2A, shadowAmt: 0.12,
    grain: 0.35, grainSize: 0.35, vignette: 0.15,
  ),
  // Portra 400: soft, warm skin, pastel muted greens, lifted shadows
  'portra': FilmLook(
    temp: 0.18, tint: 0.04, contrast: -0.12, saturation: -0.10, shadows: 0.22, highlights: -0.18, fade: 0.10,
    bands: _b([[0, .05], [0, .12, .35], [-.05, -.05], [.12, -.28, .1], [.05, -.20], [.0, -.18], [0, -.1], [0, 0]]),
    highlightTint: 0xFFD9B8, highlightAmt: 0.22, shadowTint: 0x7A8F8A, shadowAmt: 0.10,
    grain: 0.22, grainSize: 0.3, vignette: 0.08,
  ),
  // Ektar 100: ultra-saturated, punchy, fine grain
  'ektar': FilmLook(
    temp: 0.05, contrast: 0.32, saturation: 0.30, vibrance: 0.15, shadows: -0.05,
    bands: _b([[0, .40], [0, .15], [0, .12], [-.03, .20], [0, .10], [-.04, .30], [0, .15], [0, .20]]),
    grain: 0.08, grainSize: 0.2, vignette: 0.10,
  ),
  // Kodachrome-like: deep reds, warm whites, rich contrast (id: velvia slot is Fuji, see below)

  // ---- Fujifilm ----------------------------------------------
  // Velvia 50: extreme saturation, deep blues and greens, high contrast
  'velvia': FilmLook(
    contrast: 0.38, saturation: 0.42, vibrance: 0.28, shadows: -0.12, temp: -0.04,
    bands: _b([[0, .28], [0, .10], [0, .05], [-.06, .35], [.02, .25], [-.06, .38], [.04, .25], [0, .25]]),
    shadowTint: 0x101040, shadowAmt: 0.10, grain: 0.10, grainSize: 0.2,
  ),
  // Superia 400: cool-green cast, vivid, slightly teal shadows
  'fuji': FilmLook(
    temp: -0.10, tint: -0.12, contrast: 0.16, saturation: 0.16, shadows: 0.06,
    bands: _b([[0, .05], [0, -.05], [0, .05], [-.10, .25], [.05, .15], [0, .12], [0, 0], [.05, .20]]),
    shadowTint: 0x1F5A48, shadowAmt: 0.22, highlightTint: 0xE8FFF0, highlightAmt: 0.10,
    grain: 0.32, grainSize: 0.35, vignette: 0.10,
  ),
  // Classic Chrome-like: muted, matte, deep blues, subdued saturation
  'chrome': FilmLook(
    contrast: 0.28, saturation: -0.22, fade: 0.12, shadows: -0.08, temp: -0.04,
    bands: _b([[0, .05], [0, -.12], [0, -.15], [0, -.20], [0, -.10], [.02, .15, -.2], [0, -.1], [0, 0]]),
    shadowTint: 0x1A3350, shadowAmt: 0.22, highlightTint: 0xF0E4D0, highlightAmt: 0.12,
    grain: 0.22, grainSize: 0.3, vignette: 0.12,
  ),
  // Astia: soft, low contrast, pastel, gentle on skin
  'astia': FilmLook(
    exposure: 0.15, contrast: -0.25, saturation: -0.05, vibrance: 0.18, fade: 0.14, shadows: 0.25, highlights: -0.20,
    temp: 0.10, tint: 0.08,
    bands: _b([[0, -.05], [0, .10, .25], [0, -.10], [.05, -.12], [0, -.08], [0, -.10], [0, 0], [0, .05]]),
    highlightTint: 0xFFE0EE, highlightAmt: 0.20,
    grain: 0.14, grainSize: 0.25,
  ),

  // ---- Cinema / special colour ------------------------------
  // CineStill 800T: tungsten balance in daylight = blue-teal, warm-red halation feel
  'cinestill': FilmLook(
    temp: -0.28, tint: -0.06, contrast: 0.20, saturation: 0.05, shadows: 0.10, exposure: 0.05,
    bands: _b([[0, .20], [0, .05], [0, 0], [0, -.10], [-.04, .20], [-.04, .25], [0, 0], [0, .10]]),
    shadowTint: 0x0B3A52, shadowAmt: 0.40, highlightTint: 0xFF9C8C, highlightAmt: 0.25,
    grain: 0.45, grainSize: 0.45, vignette: 0.18,
  ),
  // Golden hour: warm low sun
  'golden': FilmLook(
    temp: 0.42, tint: 0.05, contrast: 0.12, saturation: 0.10, vibrance: 0.12, highlights: -0.10,
    bands: _b([[0, .15], [0, .20], [0, .15], [-.10, -.05], [0, -.20], [0, -.25], [0, 0], [0, 0]]),
    highlightTint: 0xFFA840, highlightAmt: 0.32, shadowTint: 0x3A2A4A, shadowAmt: 0.14,
    vignette: 0.25, grain: 0.10,
  ),
  // Lomo: crushed, saturated, heavy vignette, cross-colour curves
  'lomo': FilmLook(leak: 0.35, dust: 0.10, 
    contrast: 0.45, saturation: 0.30, vibrance: 0.1, temp: 0.08, fade: 0.06,
    curveR: const [Pt(0, 0.02), Pt(0.5, 0.52), Pt(1, 1)],
    curveG: const [Pt(0, 0), Pt(0.5, 0.48), Pt(1, 0.98)],
    curveB: const [Pt(0, 0.08), Pt(0.5, 0.46), Pt(1, 0.92)],
    bands: _b([[0, .15], [0, .10], [0, 0], [0, .10], [0, 0], [0, .10], [0, .10], [0, .25]]),
    vignette: 0.65, grain: 0.30, grainSize: 0.4,
  ),
  // Bleach bypass: silvery, desaturated, hard contrast
  'bleach': FilmLook(
    saturation: -0.50, contrast: 0.55, shadows: -0.15, highlights: 0.10, temp: -0.04,
    grain: 0.42, grainSize: 0.4, vignette: 0.20,
  ),
  // Polaroid-ish: faded, magenta-warm, teal shadows, yellow highlights
  'polaroid': FilmLook(leak: 0.20, 
    fade: 0.30, contrast: -0.12, saturation: -0.08, temp: 0.14, tint: 0.20, shadows: 0.15,
    bands: _b([[0, .05], [0, .05], [0, .10], [0, -.15], [0, .05], [0, .10], [0, 0], [0, .1]]),
    shadowTint: 0x1F5A5A, shadowAmt: 0.28, highlightTint: 0xFFE9A8, highlightAmt: 0.22,
    vignette: 0.35, grain: 0.16,
  ),
  // Cross-process: green-yellow highlights, blue shadows, hard curves
  'xpro': FilmLook(
    contrast: 0.40, saturation: 0.30, vibrance: 0.10,
    curveR: const [Pt(0, 0), Pt(0.35, 0.22), Pt(0.7, 0.78), Pt(1, 1)],
    curveG: const [Pt(0, 0.04), Pt(0.5, 0.58), Pt(1, 1)],
    curveB: const [Pt(0, 0.14), Pt(0.5, 0.44), Pt(1, 0.82)],
    shadowTint: 0x2040A0, shadowAmt: 0.18, highlightTint: 0xC8F060, highlightAmt: 0.20,
    grain: 0.25, vignette: 0.20,
  ),
  // Faded vintage colour
  'faded': FilmLook(dust: 0.25, 
    fade: 0.50, contrast: -0.18, saturation: -0.15, temp: 0.20,
    shadowTint: 0x2F6A6A, shadowAmt: 0.18, highlightTint: 0xF5E6C8, highlightAmt: 0.18,
    grain: 0.30, vignette: 0.22,
  ),

  // ---- Toned monochrome -------------------------------------
  'cyano': FilmLook(
    mono: true, contrast: 0.30,
    shadowTint: 0x0A2A5C, shadowAmt: 0.95, highlightTint: 0x9ECBFF, highlightAmt: 0.65,
    grain: 0.28, vignette: 0.15,
  ),
  'redscale': FilmLook(leak: 0.30, 
    mono: true, contrast: 0.30, saturation: 0,
    shadowTint: 0x6A0A00, shadowAmt: 0.95, highlightTint: 0xFFA030, highlightAmt: 0.85, balance: -0.1,
    grain: 0.35, vignette: 0.25,
  ),
  'sepia': FilmLook(
    mono: true, contrast: 0.15,
    shadowTint: 0x3B2410, shadowAmt: 0.90, highlightTint: 0xE6C79A, highlightAmt: 0.80,
    grain: 0.25, vignette: 0.25,
  ),
  'sepiasoft': FilmLook(dust: 0.35, 
    mono: true, contrast: -0.10, fade: 0.30,
    shadowTint: 0x4A3220, shadowAmt: 0.65, highlightTint: 0xF0DCC0, highlightAmt: 0.65,
    grain: 0.20, vignette: 0.15,
  ),

  // ---- Black & white ----------------------------------------
  'ilford': FilmLook(
    mono: true, contrast: 0.35, shadows: 0.05, fade: 0.04, grain: 0.55, grainSize: 0.45, vignette: 0.12,
  ),
  'hp5': FilmLook(
    mono: true, mixR: 0.28, mixG: 0.56, mixB: 0.16, contrast: 0.12, fade: 0.10, grain: 0.50, grainSize: 0.4, vignette: 0.10,
  ),
  'trix': FilmLook(
    mono: true, contrast: 0.52, shadows: -0.10, highlights: 0.10, grain: 0.85, grainSize: 0.6, vignette: 0.20,
  ),
  'noir': FilmLook(
    mono: true, mixR: 0.40, mixG: 0.45, mixB: 0.15, contrast: 0.70, shadows: -0.30, exposure: -0.20,
    vignette: 0.40, grain: 0.50, grainSize: 0.45,
  ),
  'highkey': FilmLook(
    mono: true, exposure: 0.45, contrast: -0.20, fade: 0.08, shadows: 0.40, grain: 0.20,
  ),
};

FilmLook lookFor(String id) => defaultLooks[id] ?? FilmLook.identity;
