# Power: measurements and the battery plan

## Measured (2026-11-24, 5 V input, firmware before the single-timeout change)

| State | Power | ≈ current at 5 V |
|---|---|---|
| Shot with flash | 1.29 W | 258 mA |
| Shot without flash | 1.0 W | 200 mA |
| Awake, waiting (sensor streaming, CPU 240 MHz) | 0.7 W | 140 mA |
| Sensor off, CPU still 240 MHz (old 10 s stage) | 0.44 W | 88 mA |
| Standby (CPU 80 MHz, BLE connected) | 0.24 W | 48 mA |

Since then the firmware goes straight from awake to standby after one timeout (`idle:<s>`, default
10 s), yields 1 ms per loop while awake and unmounts the SD card in standby (boards with PSRAM).
Measure again after flashing.

## What software cannot go below

- BLE modem sleep is already on in the Arduino core (`CONFIG_BTDM_CTRL_MODEM_SLEEP=y`, low-power
  clock = main crystal).
- The CPU cannot go below 80 MHz while Bluetooth runs.
- No automatic light sleep / frequency scaling: the prebuilt Arduino core has `CONFIG_PM_ENABLE`
  off, and the AI-Thinker board has no 32 kHz crystal (needed to keep a BLE link through light sleep).
- Deep sleep drops the BLE link, so it was removed: the power switch does the same job.

Of the ~48 mA in standby, roughly 20–25 mA is the ESP32 + BLE (estimate, not measured separately).
The rest is the board: the AMS1117 regulator (~5 mA quiescent), SD card, PSRAM, the power LED, and the
CH340 USB chip when it is powered through the ESP32-CAM-MB programming board.

## Hardware plan (to do)

Battery: single Li-ion cell, 400–800 mAh, charged by a **TP4056** module.

1. **Use a TP4056 module with protection** (DW01A + FS8205 on board, the 6-pin `IN+/IN-/B+/B-/OUT+/OUT-`
   version). Load and power switch on `OUT+`/`OUT-`, never straight on the cell.
2. **Load sharing while charging.** With the camera on while it charges, the TP4056 sees battery +
   camera current, may never reach its 1/10 termination current and keeps the cell at 4.2 V. Add a
   load-sharing path: P-MOSFET (e.g. AO3401) from the cell to the load, gate to USB 5 V through
   10 kΩ to GND, plus a Schottky diode (e.g. SS14) from USB 5 V to the load. With USB in, the load
   runs from USB and the cell only charges.
3. **Feed 3.3 V directly, skip boost + AMS1117.** The cell gives 3.0–4.2 V. Boosting to 5 V and dropping
   to 3.3 V in the on-board AMS1117 wastes about 35–40% in every state. Instead put a low-dropout,
   low-quiescent regulator from the cell to the board's **3V3 pin** and leave the 5 V pin unconnected:
   - **RT9080-33** (600 mA, ~2 µA Iq), **ME6211C33** (500 mA, ~40 µA Iq), or **AP2112K-3.3** (600 mA).
     Must handle the ~260 mA peak of a flash shot (more if the flash LED is on the 3.3 V rail).
   - 10 µF ceramic in and out of the regulator, plus 100–470 µF low-ESR near the ESP32 for the Wi-Fi /
     flash current spikes (brownout resets otherwise).
   - Below ~3.4 V on the cell the rail sags under 3.3 V. The ESP32 runs to ~3.0 V, so that is fine;
     for the full cell range use a buck-boost (TPS63001/TPS63020) instead — more parts, ~90% efficient.
   - Check where the flash LED is powered from on this board before relying on the 3.3 V path.
4. **Remove the board's red power LED** (a few mA forever).
5. **Never measure or run from the ESP32-CAM-MB board** in normal use: its CH340 draws power all the time.

Rough battery life from the 0.24 W standby figure (not measured on battery):
- boost to 5 V + AMS1117: ~48 mA at 5 V → ~75 mA from the cell → 600 mAh ≈ 8 h of standby
- LDO to 3V3 directly: ~40 mA from the cell → 600 mAh ≈ 15 h of standby

## Battery level (later)

There is no free ADC pin on the AI-Thinker board with the SD card and the buttons in use. A battery
gauge needs either a divider on a freed pin (ADC1 only: ADC2 does not work with Wi-Fi on) or an I²C
fuel gauge (MAX17048) sharing the camera's SCCB pins.

## Battery level (firmware 1.7.0+)

The AI-Thinker board has no free ADC pin: GPIO 2/14/15 are the SD card, 4 the flash, 12 / 13 / 3 the
buttons (12 must also be low at boot, so a divider there stops the board from starting), 33 the red LED,
and the camera takes the rest. Two ways that work:

1. **MAX17048 fuel gauge module** (recommended, ~2 USD; MAX17043 works too). It sits on the camera's own
   I2C bus, so it needs no pin, and it reports the charge % itself (it learns the cell, no calibration):
   - CELL+ / CELL- (or BAT+ / GND) to the battery, *after* the TP4056 protection (B+ / B-).
   - SDA to **GPIO26**, SCL to **GPIO27**, GND to GND. These are not on the header: solder to the camera
     bus pull-up resistors next to the camera connector (or the connector pins). Leave the module's own
     pull-ups off if it has jumpers (the board already has them).
   - Address 0x36 (the OV2640 is 0x30). The firmware finds it at boot ("Battery: fuel gauge found" in
     the log); without it the app simply shows no battery line.
2. **Divider on a freed ADC pin**: e.g. remove the red status LED and use GPIO33 (ADC1, works with
   Wi-Fi on): battery+ -> 100 kΩ -> GPIO33 -> 100 kΩ -> GND, build with `-DBATTERY_ADC_PIN=33`
   (`BATTERY_DIVIDER_X100` 200 for equal resistors). The % comes from a Li-ion voltage curve, so it is
   rough and drops a little while the camera works. You lose the red LED signals (self-timer, warnings).
