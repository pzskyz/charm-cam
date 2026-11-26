#ifndef LOG_H
#define LOG_H

// ============================================================
// LOG — text output on UART0 TX (GPIO1) without the Arduino `Serial` object.
//
// Why: using HardwareSerial links the full UART driver, which costs ~2.7 KB
// of the ESP32's scarce IRAM. With Wi-Fi + camera + SD + BLE the IRAM is
// already full (link error "iram0_0_seg overflowed"), so the firmware
// writes characters straight through the chip ROM console instead. Same
// output on the same pin at the same 115200 baud; there is just no serial
// *input* (GPIO3/RX is free for the Wi-Fi button).
//
// FEATURE_SIM uses the normal Serial object (works over native USB too).
//
// LOG is a Print: LOG.println(), LOG.printf(), Update.printError(LOG) ...
// DEBUG_LOG 0 silences the UART (e.g. when GPIO1 drives a LED).
//
// Every line also goes into a RAM ring buffer (LOG_RING_SIZE, newest kept), prefixed with the uptime,
// which the phone app reads over BLE (xfer request "log", Camera settings -> Camera log). One copy for
// the whole firmware (inline variables), written under a spinlock (the live view task logs too).
// ============================================================

#include <Print.h>
#include "esp_rom_sys.h"
#include "esp_rom_uart.h"
#include "freertos/FreeRTOS.h"
#include "esp_timer.h"

#ifndef DEBUG_LOG
#define DEBUG_LOG 1
#endif

#ifndef LOG_RING_SIZE
#define LOG_RING_SIZE 6144
#endif

struct LogRing {
  static inline char buf[LOG_RING_SIZE];
  static inline size_t head = 0;      // next write position
  static inline bool full = false;
  static inline bool lineStart = true;
  static inline portMUX_TYPE mux = portMUX_INITIALIZER_UNLOCKED;

  static void putRaw(char c) {
    buf[head] = c;
    head = (head + 1) % LOG_RING_SIZE;
    if (head == 0) full = true;
  }
  static void put(uint8_t c) {
    if (c == '\r') return;
    portENTER_CRITICAL_SAFE(&mux);
    if (lineStart) {
      char ts[16];
      unsigned long s = (unsigned long)(esp_timer_get_time() / 1000000ULL);
      int n = snprintf(ts, sizeof(ts), "[%lu:%02lu] ", s / 60, s % 60);
      for (int i = 0; i < n; i++) putRaw(ts[i]);
      lineStart = false;
    }
    putRaw((char)c);
    if (c == '\n') lineStart = true;
    portEXIT_CRITICAL_SAFE(&mux);
  }
  // Oldest to newest; a partial first line (overwritten start) is dropped.
  static size_t copy(char* out, size_t max) {
    portENTER_CRITICAL_SAFE(&mux);
    size_t len = full ? LOG_RING_SIZE : head;
    size_t start = full ? head : 0;
    if (len > max) { start = (start + (len - max)) % LOG_RING_SIZE; len = max; }
    for (size_t i = 0; i < len; i++) out[i] = buf[(start + i) % LOG_RING_SIZE];
    portEXIT_CRITICAL_SAFE(&mux);
    size_t skip = 0;
    if (full) { while (skip < len && out[skip] != '\n') skip++; if (skip < len) skip++; }
    if (skip) { memmove(out, out + skip, len - skip); len -= skip; }
    return len;
  }
};

struct UartLog : public Print {
  size_t write(uint8_t c) override {
    LogRing::put(c);
#if DEBUG_LOG && FEATURE_SIM
    Serial.write(c);   // simulator boards have IRAM to spare and often native USB
#elif DEBUG_LOG
    if (c == '\n') esp_rom_output_tx_one_char('\r');
    esp_rom_output_tx_one_char(c);
#endif
    return 1;
  }
  size_t write(const uint8_t* buf, size_t n) override {
    for (size_t i = 0; i < n; i++) write(buf[i]);
    return n;
  }
};

static UartLog LOG;

#endif
