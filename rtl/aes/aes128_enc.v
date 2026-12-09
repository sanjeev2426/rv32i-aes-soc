`timescale 1ns/1ps
// AES-128 encryption engine (FIPS-197).
//  * One round per clock, key schedule computed on the fly: 10 cycles per block
//    after start (initial AddRoundKey happens in the start cycle).
//  * 16 S-boxes for SubBytes, 4 for the key schedule.
//  * Byte order follows FIPS-197: bits [127:120] are byte 0; column c holds
//    bytes 4c..4c+3 (rows 0..3).
module aes128_enc (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         start,      // ignored while busy
    input  wire [127:0] key,
    input  wire [127:0] block,
    output reg  [127:0] result,     // valid from the done pulse until the next start
    output reg          busy,
    output reg          done        // one-cycle pulse when result is updated
);
    reg [127:0] state, rk;
    reg [7:0]   rcon;
    reg [3:0]   round;

    // ---------------------------------------------------------------- SubBytes
    wire [127:0] sb;
    genvar g;
    generate for (g = 0; g < 16; g = g + 1) begin : g_sb
        aes_sbox u_sb (.a(state[127 - 8*g -: 8]), .y(sb[127 - 8*g -: 8]));
    end endgenerate

    // --------------------------------------------------------------- ShiftRows
    // output byte (row r, column c) = input byte (row r, column (c + r) mod 4)
    wire [127:0] sr;
    generate for (g = 0; g < 16; g = g + 1) begin : g_sr
        localparam integer R = g % 4, C = g / 4;
        assign sr[127 - 8*g -: 8] = sb[127 - 8*(4*((C + R) % 4) + R) -: 8];
    end endgenerate

    // -------------------------------------------------------------- MixColumns
    function [7:0] xt;   // multiply by x in GF(2^8)
        input [7:0] b;
        xt = {b[6:0], 1'b0} ^ (b[7] ? 8'h1b : 8'h00);
    endfunction
    function [31:0] mixcol;
        input [31:0] c;
        reg [7:0] a0, a1, a2, a3;
        begin
            {a0, a1, a2, a3} = c;
            mixcol = {xt(a0) ^ xt(a1) ^ a1 ^ a2 ^ a3,
                      a0 ^ xt(a1) ^ xt(a2) ^ a2 ^ a3,
                      a0 ^ a1 ^ xt(a2) ^ xt(a3) ^ a3,
                      xt(a0) ^ a0 ^ a1 ^ a2 ^ xt(a3)};
        end
    endfunction
    wire [127:0] mc = {mixcol(sr[127:96]), mixcol(sr[95:64]), mixcol(sr[63:32]), mixcol(sr[31:0])};

    // ------------------------------------------------------------ key schedule
    wire [31:0] w3 = rk[31:0];
    wire [31:0] subrot;
    aes_sbox u_ks0 (.a(w3[23:16]), .y(subrot[31:24]));   // RotWord then SubWord
    aes_sbox u_ks1 (.a(w3[15:8]),  .y(subrot[23:16]));
    aes_sbox u_ks2 (.a(w3[7:0]),   .y(subrot[15:8]));
    aes_sbox u_ks3 (.a(w3[31:24]), .y(subrot[7:0]));
    wire [31:0] n0 = rk[127:96] ^ subrot ^ {rcon, 24'd0};
    wire [31:0] n1 = rk[95:64] ^ n0;
    wire [31:0] n2 = rk[63:32] ^ n1;
    wire [31:0] n3 = rk[31:0]  ^ n2;
    wire [127:0] rk_next = {n0, n1, n2, n3};

    wire last = (round == 4'd10);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= 128'd0; rk <= 128'd0; rcon <= 8'h01; round <= 4'd0;
            result <= 128'd0; busy <= 1'b0; done <= 1'b0;
        end else begin
            done <= 1'b0;
            if (!busy) begin
                if (start) begin
                    state <= block ^ key;          // round 0: AddRoundKey
                    rk    <= key;
                    rcon  <= 8'h01;
                    round <= 4'd1;
                    busy  <= 1'b1;
                end
            end else begin
                state <= (last ? sr : mc) ^ rk_next;
                rk    <= rk_next;
                rcon  <= xt(rcon);
                round <= round + 4'd1;
                if (last) begin
                    result <= sr ^ rk_next;
                    busy   <= 1'b0;
                    done   <= 1'b1;
                end
            end
        end
    end
endmodule
