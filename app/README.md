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
