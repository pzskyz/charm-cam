// ============================================================
// LIVE VIEW / WEBCAM over the hotspot — MJPEG on port 81 (esp_http_server, its own task)
// ============================================================
//   http://192.168.4.1:81/          a page with the live picture (rotated like the photos)
//   http://192.168.4.1:81/stream    multipart/x-mixed-replace MJPEG: browsers, OBS (Media Source),
//                                   ffmpeg -> v4l2loopback, the phone app's viewfinder
//        ?size=qvga|vga|svga|xga|sxga|uxga   default STREAM_SIZE_DEFAULT, capped at the photo size max
// One viewer at a time (a second one gets 503). Only on boards with PSRAM: without it the camera is
// stopped while the hotspot runs (see wifiStart). The sensor delivers frames sideways when it is
// mounted rotated (CAPTURE_ROTATION): the page rotates them, other viewers have to (OBS: Transform).
// A photo taken while streaming switches the sensor to the photo size for that one frame.
// Every frame counts as Wi-Fi activity, so the hotspot does not time out under a viewer.

#if !FEATURE_SIM
// esp_http_server.h is included by the main sketch (Arduino puts the generated prototypes above this file)

static httpd_handle_t   streamHttpd   = nullptr;
static SemaphoreHandle_t camMutex     = nullptr;
static volatile bool    streamActive  = false;
static volatile int     streamSizeIdx = -1;   // size the sensor is set to for the stream
static volatile uint16_t streamFpsX10 = 0;    // frames per second x10, for the status
static const framesize_t STREAM_FS[] = {FRAMESIZE_QVGA, FRAMESIZE_VGA, FRAMESIZE_SVGA, FRAMESIZE_XGA, FRAMESIZE_SXGA, FRAMESIZE_UXGA};

void camLock()   { if (camMutex) xSemaphoreTake(camMutex, portMAX_DELAY); }
void camUnlock() { if (camMutex) xSemaphoreGive(camMutex); }

// Under camLock(): a photo while streaming needs the photo size and quality for its frame.
void streamBeforeCapture() {
  if (!streamActive || streamSizeIdx == photoSizeActive) return;
  sensor_t* s = esp_camera_sensor_get();
  if (!s) return;
  s->set_framesize(s, STREAM_FS[photoSizeActive]);
  proApplySensor();          // photo quality
  camWarmFrames += 2;        // frames still in flight are the stream size
}

void streamAfterCapture() {
  if (!streamActive || streamSizeIdx == photoSizeActive) return;
  sensor_t* s = esp_camera_sensor_get();
  if (!s) return;
  s->set_framesize(s, STREAM_FS[streamSizeIdx]);
  proApplySensor();          // night clock divider (the driver rewrote it)
  s->set_quality(s, STREAM_JPEG_QUALITY);
}

bool streamRunning() { return streamActive; }
int  streamFps10()   { return streamFpsX10; }

static const char STREAM_PAGE[] PROGMEM = R"HTML(<!doctype html><html><head><meta name=viewport content="width=device-width,initial-scale=1">
<title>Charm-Cam live</title><style>body{margin:0;background:#111;color:#ddd;font:14px sans-serif;text-align:center}
#w{display:flex;align-items:center;justify-content:center;height:85vh;overflow:hidden}img{max-width:85vh;max-height:95vw}
p{margin:6px}</style></head><body><div id=w><img id=v src="/stream"></div>
<p>Charm-Cam live · <a style="color:#f90" href="/stream">raw MJPEG</a> (OBS: Media Source, then Transform &rarr; Rotate)</p>
<script>var r=ROT;document.getElementById('v').style.transform='rotate('+r+'deg)'</script></body></html>)HTML";

static esp_err_t streamPageHandler(httpd_req_t* req) {
  String page = FPSTR(STREAM_PAGE);
  int deg = CAPTURE_ROTATION == 6 ? 90 : CAPTURE_ROTATION == 3 ? 180 : CAPTURE_ROTATION == 8 ? 270 : 0;
  page.replace("ROT", String(deg));
  httpd_resp_set_type(req, "text/html");
  return httpd_resp_send(req, page.c_str(), page.length());
}

static int streamSizeFromQuery(httpd_req_t* req) {
  int idx = STREAM_SIZE_DEFAULT;
  char q[32], v[8];
  if (httpd_req_get_url_query_str(req, q, sizeof(q)) == ESP_OK && httpd_query_key_value(q, "size", v, sizeof(v)) == ESP_OK) {
    for (int i = 0; i < PHOTO_SIZE_COUNT; i++) if (strcmp(v, PHOTO_SIZE_ID[i]) == 0) idx = i;
  }
  if (idx > photoSizeMax()) idx = photoSizeMax();
  return idx;
}

static esp_err_t streamHandler(httpd_req_t* req) {
  if (streamActive || !cameraOK) {
    httpd_resp_set_status(req, "503 Service Unavailable");
    return httpd_resp_send(req, streamActive ? "busy: one viewer at a time" : "camera not running", HTTPD_RESP_USE_STRLEN);
  }
  int size = streamSizeFromQuery(req);
  camLock();
  if (cameraIdleOff) sensorWake();
  sensor_t* s = esp_camera_sensor_get();
  if (s) {
    s->set_framesize(s, STREAM_FS[size]);
    proApplySensor();
    s->set_quality(s, STREAM_JPEG_QUALITY);
  }
  streamSizeIdx = size;
  streamActive = true;
  camUnlock();
  LOG.printf("Stream: start %s\n", PHOTO_SIZE_ID[size]);

  httpd_resp_set_type(req, "multipart/x-mixed-replace;boundary=frame");
  httpd_resp_set_hdr(req, "Access-Control-Allow-Origin", "*");
  httpd_resp_set_hdr(req, "Cache-Control", "no-store");
  char head[96];
  esp_err_t res = ESP_OK;
  unsigned long winStart = millis();
  int winFrames = 0;
  uint32_t frames = 0;
  while (res == ESP_OK) {
    camLock();
    camera_fb_t* fb = esp_camera_fb_get();
    if (!fb) { camUnlock(); res = ESP_FAIL; break; }
    int n = snprintf(head, sizeof(head), "--frame\r\nContent-Type: image/jpeg\r\nContent-Length: %u\r\n\r\n", (unsigned)fb->len);
    res = httpd_resp_send_chunk(req, head, n);
    if (res == ESP_OK) res = httpd_resp_send_chunk(req, (const char*)fb->buf, fb->len);
    if (res == ESP_OK) res = httpd_resp_send_chunk(req, "\r\n", 2);
    esp_camera_fb_return(fb);
    camUnlock();
    frames++;
    winFrames++;
    touchWifi();
    lastActivityMs = millis();
    unsigned long now = millis();
    if (now - winStart >= 2000) {
      streamFpsX10 = (uint16_t)(winFrames * 10000UL / (now - winStart));
      winFrames = 0;
      winStart = now;
    }
    vTaskDelay(1);
  }
  camLock();
  streamActive = false;
  streamFpsX10 = 0;
  if (s) {
    s->set_framesize(s, STREAM_FS[photoSizeActive]);
  }
  proApplySensor();   // photo quality back
  camWarmFrames += 2;
  camUnlock();
  LOG.printf("Stream: stop after %lu frames\n", (unsigned long)frames);
  return res;
}

void streamStart() {
  if (streamHttpd || !psramFound()) return;
  if (!camMutex) camMutex = xSemaphoreCreateMutex();
  httpd_config_t cfg = HTTPD_DEFAULT_CONFIG();
  cfg.server_port = 81;
  cfg.ctrl_port = 32769;
  cfg.stack_size = 6144;
  cfg.max_open_sockets = 3;
  cfg.lru_purge_enable = true;
  if (httpd_start(&streamHttpd, &cfg) != ESP_OK) { streamHttpd = nullptr; LOG.println("Stream: server failed"); return; }
  httpd_uri_t page = { .uri = "/", .method = HTTP_GET, .handler = streamPageHandler, .user_ctx = nullptr };
  httpd_uri_t strm = { .uri = "/stream", .method = HTTP_GET, .handler = streamHandler, .user_ctx = nullptr };
  httpd_register_uri_handler(streamHttpd, &page);
  httpd_register_uri_handler(streamHttpd, &strm);
  LOG.println("Stream: http://192.168.4.1:81/");
}

void streamStop() {
  if (!streamHttpd) return;
  httpd_stop(streamHttpd);   // ends a running stream (its send fails)
  streamHttpd = nullptr;
}

#else   // simulator: no camera, no stream
void camLock() {}
void camUnlock() {}
void streamBeforeCapture() {}
void streamAfterCapture() {}
bool streamRunning() { return false; }
int  streamFps10() { return 0; }
void streamStart() {}
void streamStop() {}
#endif
