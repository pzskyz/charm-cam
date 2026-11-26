// Host-side test for esp32cam_camera-v1.2/exif.h (no board needed).
//   g++ -I esp32cam_camera-v1.2 -o /tmp/exif_test tests/exif_test.cpp && /tmp/exif_test Gallery/kodak_16.jpg /tmp/exif_out
//   then check the written files with PIL (the command prints the one-liner to run).
#include <cstdio>
#include <cstdint>
#include <string>
#include <vector>
#include "exif.h"

static int fails = 0;
#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)

// Same splice as writeJpegWithExif: SOI, our APP1, then the rest of the source JPEG.
static void writeWith(const std::vector<uint8_t>& jpg, const char* path, uint8_t o, const char* dt, const char* off,
                      uint32_t us = 0, uint16_t iso = 0) {
  uint8_t seg[EXIF_APP1_MAX];
  size_t n = buildExifApp1(seg, o, dt, off, us, iso);
  CHECK(n <= EXIF_APP1_MAX);
  FILE* f = fopen(path, "wb");
  fwrite(jpg.data(), 1, 2, f); fwrite(seg, 1, n, f); fwrite(jpg.data() + 2, 1, jpg.size() - 2, f);
  fclose(f);
}

int main(int argc, char** argv) {
  if (argc < 3) { printf("usage: exif_test <src.jpg> <out prefix>\n"); return 2; }
  FILE* f = fopen(argv[1], "rb");
  if (!f) { printf("cannot open %s\n", argv[1]); return 2; }
  std::vector<uint8_t> jpg;
  int c; while ((c = fgetc(f)) != EOF) jpg.push_back((uint8_t)c);
  fclose(f);
  CHECK(jpg.size() > 4 && jpg[0] == 0xFF && jpg[1] == 0xD8);

  // The old fixed segment (orientation only) was 36 bytes with marker: keep that shape.
  uint8_t seg[EXIF_APP1_MAX];
  CHECK(buildExifApp1(seg, 6, nullptr, nullptr) == 36);
  CHECK(seg[2] == 0 && seg[3] == 0x22);

  std::string p = argv[2];
  writeWith(jpg, (p + "_full.jpg").c_str(), 6, "2026:11:25 14:03:09", "+07:00");
  writeWith(jpg, (p + "_nooff.jpg").c_str(), 1, "2026:01:02 03:04:05", nullptr);
  writeWith(jpg, (p + "_nodate.jpg").c_str(), 6, nullptr, nullptr);
  writeWith(jpg, (p + "_exp.jpg").c_str(), 6, "2026:11:26 09:10:11", "-03:30", 4000, 400);
  writeWith(jpg, (p + "_expnodate.jpg").c_str(), 6, nullptr, nullptr, 600000, 3200);
  CHECK(buildExifApp1(seg, 6, "2026:11:26 09:10:11", "-03:30", 4000, 400) <= EXIF_APP1_MAX);
  printf("%s\n", fails ? "FAILED" : "host checks OK");
  printf("python3 -I -c \"from PIL import Image;e=Image.open('%s_full.jpg').getexif();x=e.get_ifd(0x8769);"
         "assert e[274]==6 and e[306]=='2026:11:25 14:03:09' and x[36867]=='2026:11:25 14:03:09' and x[36881]=='+07:00';"
         "e=Image.open('%s_nooff.jpg').getexif();x=e.get_ifd(0x8769);assert e[274]==1 and x[36867]=='2026:01:02 03:04:05' and 36881 not in x;"
         "e=Image.open('%s_nodate.jpg').getexif();assert e[274]==6 and 306 not in e;"
         "x=Image.open('%s_exp.jpg').getexif().get_ifd(0x8769);assert float(x[33434])==1/250 and x[34855]==400 and x[36881]=='-03:30';"
         "e=Image.open('%s_expnodate.jpg').getexif();x=e.get_ifd(0x8769);assert float(x[33434])==0.6 and x[34855]==3200 and 306 not in e and 36867 not in x;"
         "Image.open('%s_full.jpg').load();print('PIL checks OK')\"\n", argv[2], argv[2], argv[2], argv[2], argv[2], argv[2]);
  return fails ? 1 : 0;
}
