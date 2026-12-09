`timescale 1ns/1ps
// GPIO (32-bit accesses).
//   0x00 OUT  RW  output register
//   0x04 DIR  RW  1 = pin driven (output enable)
//   0x08 IN   R   input pins, synchronised with two flip-flops
module gpio (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        sel,
    input  wire        we,
    input  wire [5:0]  addr,         // word index (byte address bits 7:2)
    input  wire [31:0] wdata,
    output reg  [31:0] rdata,
    input  wire [31:0] gpio_in,
    output reg  [31:0] gpio_out,
    output reg  [31:0] gpio_oe
);
    reg [31:0] in_meta, in_sync;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gpio_out <= 32'd0; gpio_oe <= 32'd0; in_meta <= 32'd0; in_sync <= 32'd0;
        end else begin
            in_meta <= gpio_in;
            in_sync <= in_meta;
            if (sel && we) begin
                case (addr)
                    6'h00: gpio_out <= wdata;
                    6'h01: gpio_oe  <= wdata;
                    default: ;
                endcase
            end
        end
    end

    always @(posedge clk) if (sel && !we) begin
        case (addr)
            6'h00: rdata <= gpio_out;
            6'h01: rdata <= gpio_oe;
            6'h02: rdata <= in_sync;
            default: rdata <= 32'd0;
        endcase
    end
endmodule
