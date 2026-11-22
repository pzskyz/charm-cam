// Adapted from github.com/jacey00001/charm-cam (sd_ssr_wrap.cpp).
// Some microSD cards time out when asked for their SD Status register (ACMD13),
// and are left mid-transfer afterwards, so the next data command fails too.
// ESP-IDF treats the SSR read as fatal during card init, yet the register only
// feeds erase-time estimates (the driver falls back to a fixed estimate).
//
// Linking with
//   -Wl,--wrap=sdmmc_init_sd_ssr -Wl,--wrap=sdmmc_check_scr
// routes those two init steps through the wrappers below: a failed SSR read is
// logged, the card is brought back to the transfer state (CMD12 if needed), and
// init carries on. Without the flags nothing calls these wrappers and the
// firmware behaves exactly as before (e.g. a plain Arduino IDE build).

#include <Arduino.h>
#include "config.h"
#if !FEATURE_SIM   // the simulator has no SD card
#include "log.h"
#include "esp_private/sdmmc_common.h"

extern "C" {

esp_err_t __real_sdmmc_init_sd_ssr(sdmmc_card_t *card) __attribute__((weak));
esp_err_t __real_sdmmc_check_scr(sdmmc_card_t *card) __attribute__((weak));

static int cardState(sdmmc_card_t *card, uint32_t *rawStatus) {
  uint32_t status = 0;
  if (sdmmc_send_cmd_send_status(card, &status) != ESP_OK) return -1;
  if (rawStatus) *rawStatus = status;
  return (int)MMC_R1_CURRENT_STATE_STATUS(status);
}

esp_err_t __wrap_sdmmc_init_sd_ssr(sdmmc_card_t *card) {
  if (!__real_sdmmc_init_sd_ssr) return ESP_OK;
  esp_err_t err = __real_sdmmc_init_sd_ssr(card);
  if (err == ESP_OK) return ESP_OK;

  uint32_t raw = 0;
  int state = cardState(card, &raw);
  LOG.printf("SD status register unreadable (0x%x); card state %d (status 0x%08x)\n", err, state, (unsigned)raw);
  if (state != MMC_R1_CURRENT_STATE_TRAN) {
    sdmmc_command_t stop = {};
    stop.opcode = MMC_STOP_TRANSMISSION;
    stop.arg = 0;
    stop.flags = SCF_RSP_R1B | SCF_CMD_AC;
    esp_err_t stopErr = sdmmc_send_cmd(card, &stop);
    for (int i = 0; i < 50; i++) {            // wait up to ~500 ms for the transfer state
      state = cardState(card, &raw);
      if (state == MMC_R1_CURRENT_STATE_TRAN) break;
      delay(10);
    }
    LOG.printf("SD stop-transfer sent (0x%x); card state now %d (status 0x%08x)\n", stopErr, state, (unsigned)raw);
  }
  LOG.println("SD continuing without the status register");
  return ESP_OK;
}

esp_err_t __wrap_sdmmc_check_scr(sdmmc_card_t *card) {
  if (!__real_sdmmc_check_scr) return ESP_OK;
  esp_err_t err = __real_sdmmc_check_scr(card);
  if (err != ESP_OK) {
    LOG.printf("SD config re-read failed (0x%x); card state %d; continuing\n", err, cardState(card, nullptr));
  }
  return ESP_OK;
}

}  // extern "C"

#endif  // !FEATURE_SIM
