// Talks to the DE10-Lite onboard ADXL345 accelerometer over 3-wire SPI.
// Steps on startup:
//   1. Set 3-wire SPI + +/-2g full-res mode  (reg 0x31 = 0x48)
//   2. Set 50 Hz update rate                 (reg 0x2C = 0x09)
//   3. Turn on measurement mode              (reg 0x2D = 0x08)
//   4. Read chip ID (should be 0xE5)         (reg 0x00)
//   5. Loop forever reading X, Y, Z (6 bytes starting at 0x32)
module accel_reader #(
    parameter SPI_HALF_DIV = 25,       // 1 MHz SPI clock
    parameter POLL_WAIT    = 1000000,  // 20 ms delay at 50 MHz
    parameter CS_WAIT      = 25        // short gap while CS_N is high
) (
    input  wire               clk,
    input  wire               reset,
    output reg                cs_n,
    output wire               sclk,
    inout  wire               sdio,
    output reg  [7:0]         sensor_id,
    output reg                id_ok,
    output reg  signed [15:0] x_val,
    output reg  signed [15:0] y_val,
    output reg  signed [15:0] z_val,
    output reg                new_data
);

    // Register commands
    localparam CMD_DATA_FORMAT = 8'h31;
    localparam VAL_DATA_FORMAT = 8'h48; // 3-wire SPI, full-res, +/-2g
    localparam CMD_BW_RATE     = 8'h2C;
    localparam VAL_BW_RATE     = 8'h09; // 50 Hz
    localparam CMD_POWER_CTL   = 8'h2D;
    localparam VAL_POWER_CTL   = 8'h08; // measure on
    localparam CMD_READ_ID     = 8'h80; // read bit + addr 0x00
    localparam CMD_READ_XYZ    = 8'hF2; // read bit + multi-byte + addr 0x32

    // Main state machine
    localparam ST_WAIT_BOOT = 0;
    localparam ST_SEND_BYTE = 1;
    localparam ST_WAIT_DONE = 2;
    localparam ST_GAP       = 3;
    localparam ST_PAUSE     = 4;

    // Which command we are currently running
    localparam STEP_FORMAT  = 0;
    localparam STEP_RATE    = 1;
    localparam STEP_POWER   = 2;
    localparam STEP_ID      = 3;
    localparam STEP_XYZ     = 4;

    reg [2:0]  state;
    reg [2:0]  step;
    reg [2:0]  byte_num;
    reg [2:0]  total_bytes;
    reg [23:0] timer;
    reg [7:0]  buf_xyz [0:5];

    // Wires to SPI master
    reg        spi_start;
    reg        spi_send_mode;
    reg  [7:0] spi_in;
    wire [7:0] spi_out;
    wire       spi_busy;
    wire       spi_done;

    spi_master #(
        .HALF_DIV(SPI_HALF_DIV)
    ) spi (
        .clk       (clk),
        .reset     (reset),
        .start     (spi_start),
        .send_mode (spi_send_mode),
        .data_in   (spi_in),
        .data_out  (spi_out),
        .busy      (spi_busy),
        .done      (spi_done),
        .sclk      (sclk),
        .sdio      (sdio)
    );

    // Pick the byte to send and whether FPGA drives the wire
    reg [7:0] next_byte;
    reg       next_send;
    always @(*) begin
        next_byte   = 8'h00;
        next_send   = 1'b1;
        total_bytes = 3'd2;

        case (step)
            STEP_FORMAT: begin
                next_byte = (byte_num == 0) ? CMD_DATA_FORMAT : VAL_DATA_FORMAT;
                next_send = 1'b1;
            end
            STEP_RATE: begin
                next_byte = (byte_num == 0) ? CMD_BW_RATE : VAL_BW_RATE;
                next_send = 1'b1;
            end
            STEP_POWER: begin
                next_byte = (byte_num == 0) ? CMD_POWER_CTL : VAL_POWER_CTL;
                next_send = 1'b1;
            end
            STEP_ID: begin
                next_byte = (byte_num == 0) ? CMD_READ_ID : 8'h00;
                next_send = (byte_num == 0); // only drive command byte
            end
            STEP_XYZ: begin
                next_byte   = (byte_num == 0) ? CMD_READ_XYZ : 8'h00;
                next_send   = (byte_num == 0);
                total_bytes = 3'd7; // 1 command + 6 data bytes
            end
            default: begin
                next_byte = 8'h00;
                next_send = 1'b0;
            end
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            state         <= ST_WAIT_BOOT;
            step          <= STEP_FORMAT;
            byte_num      <= 0;
            timer         <= 0;
            cs_n          <= 1;
            spi_start     <= 0;
            spi_send_mode <= 0;
            spi_in        <= 0;
            sensor_id     <= 0;
            id_ok         <= 0;
            x_val         <= 0;
            y_val         <= 0;
            z_val         <= 0;
            new_data      <= 0;
            buf_xyz[0] <= 0; buf_xyz[1] <= 0;
            buf_xyz[2] <= 0; buf_xyz[3] <= 0;
            buf_xyz[4] <= 0; buf_xyz[5] <= 0;
        end else begin
            spi_start <= 0;
            new_data  <= 0;

            case (state)
                // Give sensor time to wake up after reset
                ST_WAIT_BOOT: begin
                    cs_n <= 1;
                    if (timer == POLL_WAIT - 1) begin
                        timer    <= 0;
                        step     <= STEP_FORMAT;
                        byte_num <= 0;
                        state    <= ST_SEND_BYTE;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                // Start one SPI byte
                ST_SEND_BYTE: begin
                    cs_n          <= 0;
                    spi_in        <= next_byte;
                    spi_send_mode <= next_send;
                    spi_start     <= 1;
                    state         <= ST_WAIT_DONE;
                end

                // Wait for byte to finish, save reply if reading
                ST_WAIT_DONE: begin
                    if (spi_done) begin
                        if (step == STEP_ID && byte_num == 1) begin
                            sensor_id <= spi_out;
                            id_ok     <= (spi_out == 8'hE5);
                        end
                        if (step == STEP_XYZ && byte_num >= 1) begin
                            buf_xyz[byte_num - 1] <= spi_out;
                        end

                        if (byte_num == total_bytes - 1) begin
                            cs_n  <= 1;
                            timer <= 0;
                            if (step == STEP_XYZ) begin
                                x_val    <= {buf_xyz[1], buf_xyz[0]};
                                y_val    <= {buf_xyz[3], buf_xyz[2]};
                                z_val    <= {spi_out,    buf_xyz[4]};
                                new_data <= 1;
                                state    <= ST_PAUSE;
                            end else begin
                                state    <= ST_GAP;
                            end
                        end else begin
                            byte_num <= byte_num + 1;
                            state    <= ST_SEND_BYTE;
                        end
                    end
                end

                // Short pause between init commands
                ST_GAP: begin
                    cs_n <= 1;
                    if (timer == CS_WAIT - 1) begin
                        timer    <= 0;
                        byte_num <= 0;
                        step     <= step + 1;
                        state    <= ST_SEND_BYTE;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                // Wait 20 ms before next X/Y/Z read
                ST_PAUSE: begin
                    cs_n <= 1;
                    if (timer == POLL_WAIT - 1) begin
                        timer    <= 0;
                        byte_num <= 0;
                        step     <= STEP_XYZ;
                        state    <= ST_SEND_BYTE;
                    end else begin
                        timer <= timer + 1;
                    end
                end

                default: state <= ST_WAIT_BOOT;
            endcase
        end
    end

endmodule
