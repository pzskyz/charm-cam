# Charm-Cam app (Android first)

Flutter app for the camera's BLE protocol (`../docs/ble-protocol.md`).

    flutter run                        # real camera over BLE
    flutter run --dart-define=MOCK=true  # simulated camera, no hardware

- `lib/protocol.dart` – UUIDs, status JSON, preset wire format
- `lib/link/camera_link.dart` – transport-independent interface used by the UI
- `lib/link/ble_camera.dart` – real BLE transport (flutter_reactive_ble); **not yet tested on hardware**
- `lib/link/mock_camera.dart` – firmware simulator used for UI work and tests

First connection: hold the camera's Wi-Fi button 6 s (pairing window), then Connect;
Android shows the pairing dialog on the first read.

## Getting photos

"Get photos" sends `wifi:1` over BLE, reads the one-time hotspot password, joins the
hotspot for this app only (`WifiNetworkSpecifier`, Android 10+, `MainActivity.kt`),
lists rolls (`/rolls`, `/list`), downloads the chosen ones (`/photo`) into the gallery
album "Charm-Cam", then leaves the hotspot and sends `wifi:0`.
Only developed rolls and digital photos are listed (the roll in progress is not).
Download, gallery export and BLE control (film, flash, digital, Flat, shutter) were tested
end to end against the ESP32-C3 simulator (`FEATURE_SIM`) and an Android phone. They have
not been tested against a real ESP32-CAM yet, and automatic BLE reconnect after a camera
reset is not confirmed (manual Connect works).

## Tabs

- **Camera**: connect, status card (film / preset origin / Flat), film strip, shutter, mode, flash, camera presets.
- **Presets**: the whole look library (search, filter chips, sort, preview on a sample or on your own photo).
- **Develop**: pick any photo from the phone, apply a look, export. Everything exported is listed.
- **Rotate, mirror, crop, zoom** (icons on the photo): rotate 90° either way, mirror left-right or upside down, straighten (-45°..45°, in the crop screen; the largest same-shape area is kept so no empty corners), crop freeform or 1:1 / 4:3 / 3:2 / 16:9 (and portrait versions), pinch, drag to pan or double-tap to zoom right on the picture while you edit (a sharper render swaps in when you stop). One finger drags the intensity at normal size. The export keeps the geometry; the crop follows later rotations.

## Looks and presets

- The OV2640 outputs JPEG only (no RAW), so the camera bakes a light sensor look and the phone does
  the real "develop" (`lib/look/`: tone, white balance, 8 colour bands, split toning, B&W mixer,
  grain, vignette). Preview and export use the same code.
- `lib/presets/`: about 115 built-in presets: the camera's 24 films, ~42 stock/style looks,
  and the fixed packs **Li01–Li21** and **Ka01–Ka27 + Ka200** (`packs.dart`).
- Built-in presets are never overwritten. Edit / Mix / "Save as new preset" create your own
  (filter chip *Mine*). Each preset has an intensity 0–100 %; favourites and use counts drive the
  *Priority* sort.
- **Match another photo**: pick a reference photo and the app fits the develop sliders to its tones
  and colours (`look_match.dart`), lists the suggested settings, and lets you save the result.
  It matches the global grade only; a reference with very different content gives a rougher match.
- Sharing: *Copy as JSON* on a preset (`charmcam.preset` v1); the top bar of the Presets tab has
  **Back up** (copies all own presets, favourites and intensities as `charmcam.presets` v1) and **Import**
  (accepts a single preset or a backup). Imports always create new presets.
- **Store** (shop icon in the Presets tab): reads `catalog/catalog.json` from this repo (`lib/store/`), shows thumbnails rendered on-device, and **Get** adds a copy to My presets. Works offline from the last saved list. Format and how to contribute: [`../catalog/README.md`](../catalog/README.md). Catalog entries are untrusted: bad ones are skipped and values are clamped.
- Exported photos are also kept in the app (list in the Develop tab); the OS may clear them.

## Build and test

    flutter analyze && flutter test
    flutter build apk --release --split-per-abi   # use app-arm64-v8a-release.apk on current phones

Android only. `path_provider`, `shared_preferences`, `gal`, `image`, `flutter_reactive_ble`; native
channels for permissions, Wi-Fi join and photo picking live in `MainActivity.kt`.

