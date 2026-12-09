`timescale 1ns/1ps
// RV32I instruction decoder (combinational).
module rv32i_decode (
    input  wire [31:0] instr,
    output wire [4:0]  rs1,
    output wire [4:0]  rs2,
    output wire [4:0]  rd,
    output reg  [31:0] imm,
    output reg  [3:0]  alu_op,
    output reg  [1:0]  src_a,      // 0: rs1, 1: pc, 2: zero
    output reg         src_b_imm,  // 1: immediate, 0: rs2
    output reg         use_rs1,
    output reg         use_rs2,
    output reg         rd_we,
    output reg  [1:0]  wb_sel,
    output reg         is_load,
    output reg         is_store,
    output reg         is_branch,
    output reg         is_jal,
    output reg         is_jalr,
    output reg         is_fence_i,
    output reg         illegal,
    output wire [2:0]  funct3
);
    `include "rv32i_defs.vh"

    wire [6:0] opcode = instr[6:0];
    wire [6:0] funct7 = instr[31:25];
    assign funct3 = instr[14:12];
    assign rs1 = instr[19:15];
    assign rs2 = instr[24:20];
    assign rd  = instr[11:7];

    wire [31:0] imm_i = {{20{instr[31]}}, instr[31:20]};
    wire [31:0] imm_s = {{20{instr[31]}}, instr[31:25], instr[11:7]};
    wire [31:0] imm_b = {{19{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
    wire [31:0] imm_u = {instr[31:12], 12'd0};
    wire [31:0] imm_j = {{11{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};

    // ALU operation for OP / OP-IMM from funct3 (and funct7[5] where it matters)
    function [3:0] arith;
        input [2:0] f3; input alt; input is_reg;
        case (f3)
            3'b000: arith = (is_reg && alt) ? ALU_SUB : ALU_ADD;
            3'b001: arith = ALU_SLL;
            3'b010: arith = ALU_SLT;
            3'b011: arith = ALU_SLTU;
            3'b100: arith = ALU_XOR;
            3'b101: arith = alt ? ALU_SRA : ALU_SRL;
            3'b110: arith = ALU_OR;
            default: arith = ALU_AND;
        endcase
    endfunction

    always @(*) begin
        imm = 32'd0; alu_op = ALU_ADD; src_a = 2'd0; src_b_imm = 1'b0;
        use_rs1 = 1'b0; use_rs2 = 1'b0; rd_we = 1'b0; wb_sel = WB_ALU;
        is_load = 1'b0; is_store = 1'b0; is_branch = 1'b0; is_jal = 1'b0; is_jalr = 1'b0;
        is_fence_i = 1'b0; illegal = 1'b0;
        case (opcode)
            OP_LUI:   begin imm = imm_u; src_a = 2'd2; src_b_imm = 1'b1; rd_we = 1'b1; end
            OP_AUIPC: begin imm = imm_u; src_a = 2'd1; src_b_imm = 1'b1; rd_we = 1'b1; end
            OP_JAL:   begin imm = imm_j; is_jal = 1'b1; rd_we = 1'b1; wb_sel = WB_PC4; end
            OP_JALR:  begin
                imm = imm_i; is_jalr = 1'b1; use_rs1 = 1'b1; rd_we = 1'b1; wb_sel = WB_PC4;
                illegal = (funct3 != 3'b000);
            end
            OP_BRANCH: begin
                imm = imm_b; is_branch = 1'b1; use_rs1 = 1'b1; use_rs2 = 1'b1;
                illegal = (funct3 == 3'b010) || (funct3 == 3'b011);
            end
            OP_LOAD: begin
                imm = imm_i; is_load = 1'b1; use_rs1 = 1'b1; src_b_imm = 1'b1;
                rd_we = 1'b1; wb_sel = WB_MEM;
                illegal = (funct3 == 3'b011) || (funct3 == 3'b110) || (funct3 == 3'b111);
            end
            OP_STORE: begin
                imm = imm_s; is_store = 1'b1; use_rs1 = 1'b1; use_rs2 = 1'b1; src_b_imm = 1'b1;
                illegal = (funct3 > 3'b010);
            end
            OP_IMM: begin
                imm = imm_i; use_rs1 = 1'b1; src_b_imm = 1'b1; rd_we = 1'b1;
                alu_op = arith(funct3, instr[30], 1'b0);
                if (funct3 == 3'b001) illegal = (funct7 != 7'b0000000);
                if (funct3 == 3'b101) illegal = (funct7 != 7'b0000000) && (funct7 != 7'b0100000);
            end
            OP_REG: begin
                use_rs1 = 1'b1; use_rs2 = 1'b1; rd_we = 1'b1;
                alu_op = arith(funct3, instr[30], 1'b1);
                illegal = !((funct7 == 7'b0000000) ||
                            (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101)));
            end
            OP_FENCE: begin
                // FENCE is a no-op on this in-order core; FENCE.I refetches.
                is_fence_i = (funct3 == 3'b001);
                illegal = (funct3 != 3'b000) && (funct3 != 3'b001);
            end
            OP_SYSTEM: illegal = 1'b1;   // ECALL/EBREAK/CSR: no privileged support yet
            default:   illegal = 1'b1;
        endcase
        if (rd == 5'd0) rd_we = 1'b0;
    end
endmodule
