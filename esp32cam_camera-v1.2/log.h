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
// DEBUG_LOG 0 silences it completely (e.g. when GPIO1 drives a LED).
// ============================================================

#include <Print.h>
#include "esp_rom_sys.h"
#include "esp_rom_uart.h"

#ifndef DEBUG_LOG
#define DEBUG_LOG 1
#endif

struct UartLog : public Print {
  size_t write(uint8_t c) override {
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
