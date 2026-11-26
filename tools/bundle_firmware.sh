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
mkdir -p "$out"
cp "$build/esp32cam_camera-v1.2.ino.bin" "$out/charmcam.bin"
printf '%s\n' "$version" > "$out/version.txt"
echo "Bundled firmware $version ($(stat -c %s "$out/charmcam.bin") bytes) into app/assets/firmware/"
