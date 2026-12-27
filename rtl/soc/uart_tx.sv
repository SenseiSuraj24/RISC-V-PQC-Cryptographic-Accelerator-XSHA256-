`timescale 1ns / 1ps
// Minimal 8N1 UART transmitter. `start` (1 cycle) latches `data` when !busy.
module uart_tx #(
    parameter integer CLKS_PER_BIT = 434   // 50 MHz / 115200 ~= 434
) (
    input  logic       clk,
    input  logic       resetn,
    input  logic       start,
    input  logic [7:0] data,
    output logic       busy,
    output logic       tx
);
    logic [9:0]  shifter;   // {stop, data[7:0], start}
    logic [3:0]  bitcnt;
    logic [$clog2(CLKS_PER_BIT+1)-1:0] baud;

    always_ff @(posedge clk) begin
        if (!resetn) begin
            busy <= 1'b0; tx <= 1'b1; bitcnt <= 4'd0; baud <= '0; shifter <= 10'h3ff;
        end else if (!busy) begin
            tx <= 1'b1;
            if (start) begin
                shifter <= {1'b1, data, 1'b0};
                busy    <= 1'b1;
                bitcnt  <= 4'd0;
                baud    <= CLKS_PER_BIT - 1;
                tx      <= 1'b0;                 // start bit begins now
            end
        end else begin
            if (baud == 0) begin
                baud <= CLKS_PER_BIT - 1;
                if (bitcnt == 4'd9) begin
                    busy <= 1'b0;                // stop bit finished
                    tx   <= 1'b1;
                end else begin
                    bitcnt  <= bitcnt + 4'd1;
                    shifter <= {1'b1, shifter[9:1]};
                    tx      <= shifter[1];       // next bit
                end
            end else begin
                baud <= baud - 1;
            end
        end
    end
endmodule
