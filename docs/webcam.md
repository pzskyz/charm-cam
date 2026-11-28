# Live view and webcam

The camera streams MJPEG over its own hotspot (firmware 1.5.0+, boards with PSRAM).
There is no USB video: the AI-Thinker ESP32-CAM has no USB port of its own (the CH340 on the
programming board is only a serial bridge). A USB webcam / mass storage would need an ESP32-S3 board.

| URL (on the hotspot) | What |
|---|---|
| `http://192.168.4.1:81/` | page with the live picture, already rotated like the photos |
| `http://192.168.4.1:81/stream` | raw MJPEG (`multipart/x-mixed-replace`), `?size=qvga\|vga\|svga\|xga\|sxga\|uxga` (default VGA) |

One viewer at a time (a second gets `503`). Every frame counts as Wi-Fi activity, so the hotspot
stays up while someone watches and switches itself off 5 min after the last viewer. The shutter
still works while streaming: the photo is taken at the photo size, then the stream goes on.
The sensor is mounted on its side (`CAPTURE_ROTATION` 6), so the raw stream is sideways.
Streaming draws about 1 W: use USB power for long calls.

## From the phone app

Camera tab → **Live view & webcam**: the phone starts the hotspot, joins it and shows the picture
(QVGA / VGA / SVGA, fps, Shutter). **Webcam** hands the stream to a computer: the phone leaves the
hotspot (it stays on) and shows the network name, its one-time password and the URLs.
Without the app (only with the optional Wi-Fi button fitted): short-press it, join `Charm-Cam` with the configured password.

## On a computer

- **Browser**: open `http://192.168.4.1:81/`.
- **OBS → video calls**: Sources → Media Source, untick "Local file", Input `http://192.168.4.1:81/stream`,
  then Transform → Rotate 90° CW, and **Start Virtual Camera**. Zoom / Meet / Teams then see "OBS Virtual Camera".
- **Linux, without OBS** (v4l2loopback):

  ```
  sudo modprobe v4l2loopback devices=1 video_nr=10 card_label="Charm-Cam" exclusive_caps=1
  ffmpeg -f mpjpeg -i http://192.168.4.1:81/stream -vf "transpose=1,format=yuv420p" -f v4l2 /dev/video10
  ```

The computer is on the camera's network while it watches, so it has no internet over Wi-Fi
(use Ethernet or a second adapter for the call itself).
