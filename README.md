# ADXL345 tilt sensor over 3-wire SPI

A Verilog driver for the onboard DE10-Lite accelerometer with a shared SPI data line, device ID check and live tilt display.

[Project guide (PDF)](docs/tilt_sensor_guide.pdf) | [RTL](rtl/) | [Testbench](tb/tilt_tb.sv) | [DE10-Lite portfolio](https://github.com/Aman4231/DE10_Lite_Portfolio)

## Run the simulation

From the repository root, run the following command with ModelSim on your path.

~~~sh
vsim -c -do run.do
~~~

The [simulation script](run.do) compiles the RTL and runs the self-checking testbench. The verified ModelSim run reported **18 passed, 0 failed**. Check the final DONE line in the transcript.

## Build for the board

Open [the Quartus project](fpga/tilt_sensor.qpf) in Quartus Prime Lite with MAX 10 support installed. Select **Processing > Start Compilation**, then use **Tools > Programmer** to load the generated SOF onto the DE10-Lite.

## Files

```text
adxl345-spi-tilt-sensor/
├── rtl/
│   ├── spi_master.v      # 3-wire SPI Mode 3 byte sender/receiver (1 MHz)
│   ├── accel_reader.v    # Sets up ADXL345 and reads X, Y, Z at 50 Hz
│   └── tilt_top.v        # Connects sensor to LEDs (bubble level) & HEX0..HEX5
├── tb/
│   └── tilt_tb.sv        # Self-checking testbench with fake ADXL345 model
├── fpga/
│   ├── tilt_sensor.qpf   # Quartus project file
│   ├── tilt_sensor.qsf   # DE10-Lite pin assignments
│   └── tilt_sensor.sdc   # 50 MHz timing constraints
└── README.md
```

## How It Works
1. Sets `DATA_FORMAT` (`0x31`) = `0x48` (3-wire SPI, full-res, ±2g).
2. Sets `BW_RATE` (`0x2C`) = `0x09` (50 Hz update rate).
3. Sets `POWER_CTL` (`0x2D`) = `0x08` (measurement mode ON).
4. Reads chip ID (`0x00`) and checks for **`0xE5`**.
5. Loops every 20 ms reading 6 bytes (`DATAX0..DATAZ1` starting at `0xF2`).

## DE10-Lite Controls

| `SW[1:0]` | Mode | `HEX5` | `HEX4..HEX0` | `LEDR[9:0]` |
| :---: | :--- | :---: | :--- | :--- |
| `00` | **X-axis** | `H` (X) | `-` + value (hex) | Bubble level (tilt left/right) |
| `01` | **Y-axis** | `y` (Y) | `-` + value (hex) | Bubble level (tilt forward/back) |
| `10` | **Z-axis** | `2` (Z) | `-` + value (hex) | Flat on desk ≈ `+0100` (`~1g`) |
| `11` | **Chip ID test** | `d` | **`E5`** | `LEDR[0]` ON = PASS, `LEDR[9]` blinks |

- **`KEY[0]`** — Reset & re-initialize sensor.

## Verification
- **ModelSim (`tilt_tb.sv`):** `18 PASSED, 0 FAILED` (`0 Errors, 0 Warnings`).
- **Hardware:** Verified live on DE10-Lite (`E5` ID match + live X/Y/Z tilt bubble).
