#!/usr/bin/env bash
# Builds the ESP32-CAM firmware and puts it into the phone app, so the app can update the camera
# (Camera settings -> Firmware). Run it before `flutter build apk` whenever the firmware changed,
# and bump FW_VERSION in esp32cam_camera-v1.2/config.h first: the app only offers a newer version.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
build="${TMPDIR:-/tmp}/charmcam-fw-build"
out="$root/app/assets/firmware"
version="$(sed -n 's/^#define FW_VERSION "\(.*\)"/\1/p' "$root/esp32cam_camera-v1.2/config.h")"
[ -n "$version" ] || { echo "FW_VERSION not found in config.h" >&2; exit 1; }
arduino-cli compile -b esp32:esp32:esp32cam --build-path "$build" "$root/esp32cam_camera-v1.2"
# The image must fit one OTA slot of the sketch's partitions.csv (app0 size).
slot=$(awk -F, '$1 ~ /^app0/ {gsub(/ /, "", $5); print $5}' "$root/esp32cam_camera-v1.2/partitions.csv")
size=$(stat -c %s "$build/esp32cam_camera-v1.2.ino.bin")
if [ -n "$slot" ] && [ "$size" -gt $((slot)) ]; then
  echo "Firmware is $size bytes, the OTA slot is $((slot)) bytes: too big" >&2; exit 1
fi
echo "Firmware $size bytes, OTA slot $((slot)) bytes ($(( (slot - size) / 1024 )) KB free)"
if [ "$size" -gt $((0x180000)) ]; then
  echo "Note: bigger than the old 1.5 MB slots: cameras still on the old partition table need one USB flash" >&2
fi
mkdir -p "$out"
cp "$build/esp32cam_camera-v1.2.ino.bin" "$out/charmcam.bin"
printf '%s\n' "$version" > "$out/version.txt"
echo "Bundled firmware $version ($(stat -c %s "$out/charmcam.bin") bytes) into app/assets/firmware/"
