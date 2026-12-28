// Simple 3-wire SPI Mode 3 (CPOL=1, CPHA=1) byte sender/receiver.
// On DE10-Lite, ADXL345 shares one data wire (sdio) for both read and write.
module spi_master #(
    parameter HALF_DIV = 25   // 50 MHz / (2 * 25) = 1 MHz SPI clock
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       start,
    input  wire       send_mode,  // 1 = FPGA drives sdio, 0 = listen to sensor
    input  wire [7:0] data_in,
    output reg  [7:0] data_out,
    output reg        busy,
    output reg        done,
    output reg        sclk,
    inout  wire       sdio
);

    reg [15:0] clk_cnt;
    reg [2:0]  bit_cnt;
    reg        half_step;     // 0 = drive on falling edge, 1 = read on rising edge
    reg [7:0]  tx_buf;
    reg [7:0]  rx_buf;
    reg        out_bit;
    reg        drive_en;

    // Only drive sdio when sending; otherwise leave high-Z so sensor can reply
    assign sdio = drive_en ? out_bit : 1'bz;

    always @(posedge clk) begin
        if (reset) begin
            clk_cnt   <= 0;
            bit_cnt   <= 0;
            half_step <= 0;
            tx_buf    <= 0;
            rx_buf    <= 0;
            data_out  <= 0;
            busy      <= 0;
            done      <= 0;
            sclk      <= 1;   // Mode 3 clock stays HIGH when idle
            out_bit   <= 0;
            drive_en  <= 0;
        end else begin
            done <= 0;

            if (!busy) begin
                sclk    <= 1;
                clk_cnt <= 0;
                if (start) begin
                    tx_buf    <= data_in;
                    rx_buf    <= 0;
                    drive_en  <= send_mode;
                    out_bit   <= data_in[7];
                    bit_cnt   <= 7;
                    half_step <= 0;
                    busy      <= 1;
                end else begin
                    drive_en <= 0;
                end
            end else begin
                if (clk_cnt == HALF_DIV - 1) begin
                    clk_cnt <= 0;
                    if (half_step == 0) begin
                        // Falling edge: put next bit on wire
                        sclk      <= 0;
                        out_bit   <= tx_buf[7];
                        half_step <= 1;
                    end else begin
                        // Rising edge: sample incoming bit
                        sclk      <= 1;
                        rx_buf    <= {rx_buf[6:0], sdio};
                        tx_buf    <= {tx_buf[6:0], 1'b0};
                        half_step <= 0;
                        if (bit_cnt == 0) begin
                            data_out <= {rx_buf[6:0], sdio};
                            busy     <= 0;
                            done     <= 1;
                        end else begin
                            bit_cnt <= bit_cnt - 1;
                        end
                    end
                end else begin
                    clk_cnt <= clk_cnt + 1;
                end
            end
        end
    end

endmodule
