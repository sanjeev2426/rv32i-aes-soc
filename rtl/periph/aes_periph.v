`timescale 1ns/1ps
// AES-128 accelerator registers (32-bit accesses).
//   0x00 CTRL    W   bit0 = start (ignored while busy)
//   0x04 STATUS  R   bit0 = done (set when a block finishes, cleared by start), bit1 = busy
//   0x08..0x14  KEY0..KEY3   RW  key, KEY0 = bytes 0..3 (byte 0 in bits 31:24)
//   0x18..0x24  DIN0..DIN3   RW  plaintext block, same byte order
//   0x28..0x34  DOUT0..DOUT3 R   ciphertext block
// Read data is registered: it is valid the cycle after the request.
module aes_periph (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        sel,
    input  wire        we,
    input  wire [5:0]  addr,         // word index (byte address bits 7:2)
    input  wire [31:0] wdata,
    output reg  [31:0] rdata,
    output wire        irq          // level: done
);
    reg  [127:0] key, din;
    reg          done_flag;
    wire [127:0] dout;
    wire         busy, done_pulse;
    wire         start = sel && we && (addr == 6'h00) && wdata[0];

    aes128_enc u_aes (.clk(clk), .rst_n(rst_n), .start(start), .key(key), .block(din),
                      .result(dout), .busy(busy), .done(done_pulse));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key <= 128'd0; din <= 128'd0; done_flag <= 1'b0;
        end else begin
            if (done_pulse) done_flag <= 1'b1;
            else if (start && !busy) done_flag <= 1'b0;
            if (sel && we && !busy) begin
                case (addr)
                    6'h02: key[127:96] <= wdata;
                    6'h03: key[95:64]  <= wdata;
                    6'h04: key[63:32]  <= wdata;
                    6'h05: key[31:0]   <= wdata;
                    6'h06: din[127:96] <= wdata;
                    6'h07: din[95:64]  <= wdata;
                    6'h08: din[63:32]  <= wdata;
                    6'h09: din[31:0]   <= wdata;
                    default: ;
                endcase
            end
        end
    end

    always @(posedge clk) if (sel && !we) begin
        case (addr)
            6'h01: rdata <= {30'd0, busy, done_flag};
            6'h02: rdata <= key[127:96];
            6'h03: rdata <= key[95:64];
            6'h04: rdata <= key[63:32];
            6'h05: rdata <= key[31:0];
            6'h06: rdata <= din[127:96];
            6'h07: rdata <= din[95:64];
            6'h08: rdata <= din[63:32];
            6'h09: rdata <= din[31:0];
            6'h0a: rdata <= dout[127:96];
            6'h0b: rdata <= dout[95:64];
            6'h0c: rdata <= dout[63:32];
            6'h0d: rdata <= dout[31:0];
            default: rdata <= 32'd0;
        endcase
    end

    assign irq = done_flag;
endmodule
