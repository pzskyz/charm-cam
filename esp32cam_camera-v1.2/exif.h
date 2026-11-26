#ifndef EXIF_H
#define EXIF_H
// ============================================================
// EXIF APP1 builder (no Arduino dependencies: tested on the host, tests/exif_test.cpp)
//
// IFD0: Orientation, DateTime when the clock is known, a pointer to the Exif IFD when it has anything
// Exif IFD: ExposureTime, ISOSpeedRatings, DateTimeOriginal, OffsetTimeOriginal (each when known)
// Little-endian TIFF; every offset is from the TIFF header (just after "Exif\0\0").
// ============================================================
#include <stdint.h>
#include <stddef.h>
#include <string.h>

#define EXIF_APP1_MAX 192   // everything: 180 bytes

static inline void exifPut16(uint8_t* p, uint16_t v) { p[0] = v; p[1] = v >> 8; }
static inline void exifPut32(uint8_t* p, uint32_t v) { p[0] = v; p[1] = v >> 8; p[2] = v >> 16; p[3] = v >> 24; }

// type 2 = ASCII, 3 = SHORT, 4 = LONG. Values of 4 bytes or less sit in the entry itself.
static inline uint8_t* exifEntry(uint8_t* p, uint16_t tag, uint16_t type, uint32_t count, uint32_t valueOrOffset) {
  exifPut16(p, tag); exifPut16(p + 2, type); exifPut32(p + 4, count); exifPut32(p + 8, valueOrOffset);
  return p + 12;
}

// dateTime: "YYYY:MM:DD HH:MM:SS" (19 chars) or nullptr when the clock is unknown.
// offset:   "+HH:MM" (6 chars) or nullptr. exposureUs / iso: what the sensor used, 0 = unknown.
// Writes the whole segment, marker included; returns its size.
static inline size_t buildExifApp1(uint8_t* out, uint8_t orientation, const char* dateTime, const char* offset,
                                   uint32_t exposureUs = 0, uint16_t iso = 0) {
  const bool hasDate = dateTime && strlen(dateTime) == 19;
  const bool hasOff  = hasDate && offset && strlen(offset) == 6;
  const bool hasExp  = exposureUs > 0;
  const bool hasIso  = iso > 0;
  const bool hasExif = hasDate || hasExp || hasIso;
  uint8_t* tiff = out + 10;                         // FF E1, length (2), "Exif\0\0"
  memcpy(tiff, "II\x2A\x00\x08\x00\x00\x00", 8);   // little-endian, IFD0 at 8

  const uint16_t n0 = 1 + (hasDate ? 1 : 0) + (hasExif ? 1 : 0);
  const uint32_t ifd0 = 8;
  const uint32_t exifIfd = ifd0 + 2 + 12 * n0 + 4;
  const uint16_t n1 = (hasExp ? 1 : 0) + (hasIso ? 1 : 0) + (hasDate ? 1 : 0) + (hasOff ? 1 : 0);
  uint32_t data = hasExif ? exifIfd + 2 + 12 * n1 + 4 : exifIfd;
  const uint32_t dtOff  = data;  if (hasDate) data += 20;
  const uint32_t dtoOff = data;  if (hasDate) data += 20;
  const uint32_t offOff = data;  if (hasOff)  data += 8;
  const uint32_t expOff = data;  if (hasExp)  data += 8;

  // Entries in ascending tag order, as EXIF readers expect.
  uint8_t* p = tiff + ifd0;
  exifPut16(p, n0); p += 2;
  p = exifEntry(p, 0x0112, 3, 1, orientation);                  // Orientation
  if (hasDate) p = exifEntry(p, 0x0132, 2, 20, dtOff);          // DateTime
  if (hasExif) p = exifEntry(p, 0x8769, 4, 1, exifIfd);         // Exif IFD pointer
  exifPut32(p, 0); p += 4;                                       // no IFD1
  if (hasExif) {
    exifPut16(p, n1); p += 2;
    if (hasExp)  p = exifEntry(p, 0x829A, 5, 1, expOff);        // ExposureTime (RATIONAL)
    if (hasIso)  p = exifEntry(p, 0x8827, 3, 1, iso);           // ISOSpeedRatings
    if (hasDate) p = exifEntry(p, 0x9003, 2, 20, dtoOff);       // DateTimeOriginal
    if (hasOff)  p = exifEntry(p, 0x9011, 2, 7, offOff);        // OffsetTimeOriginal
    exifPut32(p, 0); p += 4;
  }
  if (hasDate) {
    memcpy(tiff + dtOff, dateTime, 19);  tiff[dtOff + 19] = 0;
    memcpy(tiff + dtoOff, dateTime, 19); tiff[dtoOff + 19] = 0;
  }
  if (hasOff) { memcpy(tiff + offOff, offset, 6); tiff[offOff + 6] = 0; tiff[offOff + 7] = 0; }
  if (hasExp) {
    // 1/N s for short times (what cameras and galleries show), else microseconds over a million.
    uint32_t num = 1, den = (1000000UL + exposureUs / 2) / exposureUs;
    if (exposureUs >= 500000UL || den == 0) { num = exposureUs; den = 1000000UL; }
    exifPut32(tiff + expOff, num); exifPut32(tiff + expOff + 4, den);
  }
  const size_t total = 10 + data;                   // whole segment
  out[0] = 0xFF; out[1] = 0xE1;                     // length is big-endian, like every JPEG segment
  out[2] = (uint8_t)((total - 2) >> 8); out[3] = (uint8_t)(total - 2);
  memcpy(out + 4, "Exif\0\0", 6);
  return total;
}

#endif
