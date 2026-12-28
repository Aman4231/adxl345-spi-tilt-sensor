// Top-level file for DE10-Lite Tilt Sensor Demo.
// Switch guide:
//   SW[1:0] = 00 -> X axis (tilt left/right)
//   SW[1:0] = 01 -> Y axis (tilt forward/back)
//   SW[1:0] = 10 -> Z axis (flat on desk ~0100)
//   SW[1:0] = 11 -> Sensor ID check (should show E5 and light LEDR[0])
//   KEY[0]       -> Reset
module tilt_top (
    input  wire        MAX10_CLK1_50,
    input  wire [1:0]  KEY,
    input  wire [9:0]  SW,
    output reg  [9:0]  LEDR,
    output wire [7:0]  HEX0,
    output wire [7:0]  HEX1,
    output wire [7:0]  HEX2,
    output wire [7:0]  HEX3,
    output wire [7:0]  HEX4,
    output wire [7:0]  HEX5,
    output wire        GSENSOR_CS_N,
    output wire        GSENSOR_SCLK,
    inout  wire        GSENSOR_SDI,
    inout  wire        GSENSOR_SDO
);

    // Unused in 3-wire SPI mode
    assign GSENSOR_SDO = 1'bz;

    wire reset = ~KEY[0];   // KEY buttons are active-LOW

    wire [7:0]         sensor_id;
    wire               id_ok;
    wire signed [15:0] x_raw, y_raw, z_raw;
    wire               new_data;

    accel_reader reader (
        .clk       (MAX10_CLK1_50),
        .reset     (reset),
        .cs_n      (GSENSOR_CS_N),
        .sclk      (GSENSOR_SCLK),
        .sdio      (GSENSOR_SDI),
        .sensor_id (sensor_id),
        .id_ok     (id_ok),
        .x_val     (x_raw),
        .y_val     (y_raw),
        .z_val     (z_raw),
        .new_data  (new_data)
    );

    // Blink LEDR[9] slowly in ID mode to show the board is alive
    reg [23:0] blink_cnt = 0;
    reg        blink_led = 0;
    always @(posedge MAX10_CLK1_50) begin
        if (reset) begin
            blink_cnt <= 0;
            blink_led <= 0;
        end else if (blink_cnt == 12_499_999) begin
            blink_cnt <= 0;
            blink_led <= ~blink_led;
        end else begin
            blink_cnt <= blink_cnt + 1;
        end
    end

    // Slow down display refresh so numbers are easy to read
    reg [1:0]         slow_cnt;
    reg signed [15:0] x_show, y_show, z_show;
    always @(posedge MAX10_CLK1_50) begin
        if (reset) begin
            slow_cnt <= 0;
            x_show   <= 0;
            y_show   <= 0;
            z_show   <= 0;
        end else if (new_data) begin
            slow_cnt <= slow_cnt + 1;
            if (slow_cnt == 0) begin
                x_show <= x_raw;
                y_show <= y_raw;
                z_show <= z_raw;
            end
        end
    end

    // Pick which axis to show
    reg signed [15:0] axis_val;
    always @(*) begin
        case (SW[1:0])
            2'b00:   axis_val = x_show;
            2'b01:   axis_val = y_show;
            2'b10:   axis_val = z_show;
            default: axis_val = 0;
        endcase
    end

    wire        is_minus = axis_val[15];
    wire [15:0] mag      = is_minus ? (~axis_val + 16'd1) : axis_val;

    // Moving LED bubble (like a spirit level)
    always @(*) begin
        if (SW[1:0] == 2'b11)       LEDR = {blink_led, 8'd0, id_ok};
        else if (axis_val < -200)   LEDR = 10'b10_0000_0000;
        else if (axis_val < -140)   LEDR = 10'b01_0000_0000;
        else if (axis_val < -85)    LEDR = 10'b00_1000_0000;
        else if (axis_val < -32)    LEDR = 10'b00_0100_0000;
        else if (axis_val <= 32)    LEDR = 10'b00_0011_0000; // center (flat)
        else if (axis_val <= 85)    LEDR = 10'b00_0000_1000;
        else if (axis_val <= 140)   LEDR = 10'b00_0000_0100;
        else if (axis_val <= 200)   LEDR = 10'b00_0000_0010;
        else                        LEDR = 10'b00_0000_0001;
    end

    // Convert a 4-bit hex digit to DE10-Lite active-LOW 7-segment pattern
    function [7:0] hex_to_seg;
        input [3:0] num;
        begin
            case (num)
                4'h0: hex_to_seg = 8'b1100_0000;
                4'h1: hex_to_seg = 8'b1111_1001;
                4'h2: hex_to_seg = 8'b1010_0100;
                4'h3: hex_to_seg = 8'b1011_0000;
                4'h4: hex_to_seg = 8'b1001_1001;
                4'h5: hex_to_seg = 8'b1001_0010;
                4'h6: hex_to_seg = 8'b1000_0010;
                4'h7: hex_to_seg = 8'b1111_1000;
                4'h8: hex_to_seg = 8'b1000_0000;
                4'h9: hex_to_seg = 8'b1001_0000;
                4'hA: hex_to_seg = 8'b1000_1000;
                4'hB: hex_to_seg = 8'b1000_0011;
                4'hC: hex_to_seg = 8'b1100_0110;
                4'hD: hex_to_seg = 8'b1010_0001;
                4'hE: hex_to_seg = 8'b1000_0110;
                4'hF: hex_to_seg = 8'b1000_1110;
                default: hex_to_seg = 8'b1111_1111;
            endcase
        end
    endfunction

    localparam [7:0] BLANK = 8'b1111_1111;
    localparam [7:0] MINUS = 8'b1011_1111;
    localparam [7:0] LTR_X = 8'b1000_1001; // looks like H/X
    localparam [7:0] LTR_Y = 8'b1001_0001; // y
    localparam [7:0] LTR_Z = 8'b1010_0100; // Z/2
    localparam [7:0] LTR_D = 8'b1010_0001; // d (ID mode)

    wire id_mode = (SW[1:0] == 2'b11);

    assign HEX5 = (SW[1:0] == 2'b00) ? LTR_X :
                  (SW[1:0] == 2'b01) ? LTR_Y :
                  (SW[1:0] == 2'b10) ? LTR_Z : LTR_D;
    assign HEX4 = id_mode ? BLANK : (is_minus ? MINUS : BLANK);
    assign HEX3 = id_mode ? BLANK : hex_to_seg(mag[15:12]);
    assign HEX2 = id_mode ? BLANK : hex_to_seg(mag[11:8]);
    assign HEX1 = id_mode ? hex_to_seg(sensor_id[7:4]) : hex_to_seg(mag[7:4]);
    assign HEX0 = id_mode ? hex_to_seg(sensor_id[3:0]) : hex_to_seg(mag[3:0]);

endmodule
