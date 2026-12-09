`timescale 1ns/1ps
// Down-counting timer with auto-reload, plus a free-running cycle counter
// (the core has no CSRs, so software uses CYCLE for timing). 32-bit accesses.
//   0x00 LOAD    RW  reload value
//   0x04 CTRL    RW  bit0 = enable, bit1 = interrupt enable
//   0x08 COUNT   RW  current count; reloads from LOAD after reaching zero
//   0x0C STATUS  RW  bit0 = expired (sticky); write 1 to clear
//   0x10 CYCLE   R   free-running cycle counter
module timer (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        sel,
    input  wire        we,
    input  wire [5:0]  addr,         // word index (byte address bits 7:2)
    input  wire [31:0] wdata,
    output reg  [31:0] rdata,
    output wire        irq
);
    reg [31:0] load, count, cycle;
    reg [1:0]  ctrl;
    reg        expired;

    wire wr_count = sel && we && (addr == 6'h02);
    wire clr      = sel && we && (addr == 6'h03) && wdata[0];
    wire tick     = ctrl[0] && !wr_count;
    wire wrap     = tick && (count == 32'd0);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            load <= 32'd0; count <= 32'd0; ctrl <= 2'b00; expired <= 1'b0; cycle <= 32'd0;
        end else begin
            cycle <= cycle + 32'd1;
            if (sel && we && addr == 6'h00) load <= wdata;
            if (sel && we && addr == 6'h01) ctrl <= wdata[1:0];
            if (wr_count)  count <= wdata;
            else if (tick) count <= (count == 32'd0) ? load : count - 32'd1;
            if (wrap)      expired <= 1'b1;      // a new expiry wins over a clear
            else if (clr)  expired <= 1'b0;
        end
    end

    always @(posedge clk) if (sel && !we) begin
        case (addr)
            6'h00: rdata <= load;
            6'h01: rdata <= {30'd0, ctrl};
            6'h02: rdata <= count;
            6'h03: rdata <= {31'd0, expired};
            6'h04: rdata <= cycle;
            default: rdata <= 32'd0;
        endcase
    end

    assign irq = expired && ctrl[1];
endmodule
