`timescale 1ns/1ps

// Self-checking testbench for the 3-wire SPI ADXL345 tilt sensor reader.
module tilt_tb;
    logic clk = 0;
    logic reset = 1;
    logic cs_n, sclk;
    tri1  sdio; // shared 3-wire SPI line with pull-up
    logic [7:0] sensor_id;
    logic id_ok;
    logic signed [15:0] x_val, y_val, z_val;
    logic new_data;

    always #10 clk = ~clk; // 50 MHz

    // Smaller delays so simulation runs fast
    accel_reader #(
        .SPI_HALF_DIV (4),
        .POLL_WAIT    (40),
        .CS_WAIT      (8)
    ) dut (
        .clk       (clk),
        .reset     (reset),
        .cs_n      (cs_n),
        .sclk      (sclk),
        .sdio      (sdio),
        .sensor_id (sensor_id),
        .id_ok     (id_ok),
        .x_val     (x_val),
        .y_val     (y_val),
        .z_val     (z_val),
        .new_data  (new_data)
    );

    // Fake ADXL345 sensor model for testing
    logic [7:0] regs [0:63];
    logic [5:0] addr;
    logic       is_read, multi_byte;
    int         bits_seen, byte_idx;
    logic [7:0] in_byte, out_byte;
    logic       sensor_drive, sensor_bit;

    assign sdio = sensor_drive ? sensor_bit : 1'bz;

    initial begin
        for (int i = 0; i < 64; i++) regs[i] = 8'h00;
        regs[6'h00]  = 8'hE5; // chip ID
        sensor_drive = 0;
        sensor_bit   = 0;
        bits_seen    = 0;
        byte_idx     = 0;
        in_byte      = 0;
        out_byte     = 0;
    end

    task automatic set_xyz(input logic signed [15:0] x,
                           input logic signed [15:0] y,
                           input logic signed [15:0] z);
        regs[6'h32] = x[7:0];  regs[6'h33] = x[15:8];
        regs[6'h34] = y[7:0];  regs[6'h35] = y[15:8];
        regs[6'h36] = z[7:0];  regs[6'h37] = z[15:8];
    endtask

    always @(negedge cs_n) begin
        bits_seen    = 0;
        byte_idx     = 0;
        in_byte      = 0;
        sensor_drive = 0;
    end

    always @(posedge cs_n) sensor_drive = 0;

    // Sensor sends data on falling edge when reading
    always @(negedge sclk) begin
        if (!cs_n && byte_idx >= 1 && is_read) begin
            sensor_drive = 1;
            sensor_bit   = out_byte[7];
            out_byte     = {out_byte[6:0], 1'b0};
        end else begin
            sensor_drive = 0;
        end
    end

    // Sensor reads command/data on rising edge
    always @(posedge sclk) begin
        if (!cs_n) begin
            if (byte_idx == 0 || !is_read)
                in_byte = {in_byte[6:0], sdio};
            bits_seen++;
            if (bits_seen == 8) begin
                bits_seen = 0;
                if (byte_idx == 0) begin
                    is_read    = in_byte[7];
                    multi_byte = in_byte[6];
                    addr       = in_byte[5:0];
                    if (is_read) out_byte = regs[addr];
                end else begin
                    if (!is_read)    regs[addr] = in_byte;
                    if (multi_byte)  addr = addr + 6'd1;
                    if (is_read)     out_byte = regs[addr];
                end
                byte_idx++;
            end
        end
    end

    // Check SPI Mode 3 rule: clock stays HIGH when chip is not selected
    int clk_errors = 0;
    int replies = 0;
    initial #2000000 $fatal(1,"No response before watchdog");
    always @(negedge clk) if (!reset && sensor_drive) begin
        replies++;
        if (dut.spi.drive_en || $isunknown(sdio))
            $fatal(1,"Shared data line contention or unknown value");
    end
    always @(posedge clk) begin
        if (!reset && cs_n && !sclk) begin
            $display("[FAIL] SCLK went LOW while CS_N was HIGH at %0t", $time);
            clk_errors++;
        end
    end

    // Simple pass/fail checker
    int passed = 0;
    int failed = 0;

    task automatic check(input string name, input int got, input int want);
        if (got === want) begin
            $display("[PASS] %s = %0d (0x%04h)", name, got, got & 16'hFFFF);
            passed++;
        end else begin
            $display("[FAIL] %s = %0d, expected %0d", name, got, want);
            failed++;
        end
    endtask

    task automatic test_xyz(input string tag,
                            input logic signed [15:0] ex,
                            input logic signed [15:0] ey,
                            input logic signed [15:0] ez);
        set_xyz(ex, ey, ez);
        @(posedge new_data);
        #1;
        check({tag, " X"}, x_val, ex);
        check({tag, " Y"}, y_val, ey);
        check({tag, " Z"}, z_val, ez);
    endtask

    initial begin
        $display("=== Tilt Sensor Testbench Started ===");
        set_xyz(16'sd120, -16'sd256, 16'sd255);

        repeat (10) @(posedge clk);
        reset = 0;

        @(posedge new_data);
        #1;

        check("DATA_FORMAT reg", regs[6'h31], 8'h48);
        check("BW_RATE reg",     regs[6'h2C], 8'h09);
        check("POWER_CTL reg",   regs[6'h2D], 8'h08);
        check("Chip ID",         sensor_id,   8'hE5);
        check("ID OK flag",      id_ok,       1);
        check("Test1 X",         x_val,       16'sd120);
        check("Test1 Y",         y_val,      -16'sd256);
        check("Test1 Z",         z_val,       16'sd255);

        test_xyz("Test2", -16'sd256,  16'sd0,    16'sd16);
        test_xyz("Test3",  16'sd0,    16'sd260, -16'sd250);
        test_xyz("Test4",  16'sd511, -16'sd512,  16'sd0);

        check("Sensor drove the shared line", replies>0, 1);
        check("SPI idle clock errors", clk_errors, 0);

        $display("===================================");
        $display("DONE: %0d PASSED, %0d FAILED", passed, failed);
        $display("===================================");
        if (failed != 0) $fatal(1, "Testbench failed!");
        $finish;
    end
endmodule
