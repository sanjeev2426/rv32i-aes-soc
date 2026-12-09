`timescale 1ns/1ps
// Dual-port synchronous RAM: port I (instruction fetch, read only) and
// port D (data, byte-write). Both ports return read data one cycle after the
// address, matching the core and a typical SRAM macro.
module soc_ram #(
    parameter integer WORDS   = 16384,            // 64 KiB
    parameter         MEMFILE = ""
) (
    input  wire                     clk,
    input  wire [$clog2(WORDS)-1:0] i_addr,
    output reg  [31:0]              i_rdata,
    input  wire                     d_en,
    input  wire [3:0]               d_wstrb,      // 0000 = read
    input  wire [$clog2(WORDS)-1:0] d_addr,
    input  wire [31:0]              d_wdata,
    output reg  [31:0]              d_rdata
);
    reg [31:0] mem [0:WORDS-1];
    integer k;
    initial begin
        for (k = 0; k < WORDS; k = k + 1) mem[k] = 32'h0000_0013;   // NOP
        if (MEMFILE != "") $readmemh(MEMFILE, mem);
    end

    always @(posedge clk) i_rdata <= mem[i_addr];

    always @(posedge clk) if (d_en) begin
        if (d_wstrb == 4'b0000) d_rdata <= mem[d_addr];
        for (k = 0; k < 4; k = k + 1)
            if (d_wstrb[k]) mem[d_addr][8*k +: 8] <= d_wdata[8*k +: 8];
    end
endmodule
