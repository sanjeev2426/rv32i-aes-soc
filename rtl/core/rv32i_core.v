`timescale 1ns/1ps
// 5-stage in-order RV32I pipeline: IF, ID, EX, MEM, WB.
//
//  * Synchronous instruction and data memories: the address is presented in
//    one cycle and the data returns in the next (maps directly to SRAM macros).
//  * Full forwarding from MEM and WB into EX; one-cycle stall for load-use.
//  * Branches and jumps resolve in EX (predict not-taken, 2-cycle penalty).
//  * FENCE is a no-op. FENCE.I redirects from MEM (after any older store has
//    written memory) and refetches the next instruction.
//  * Unprivileged RV32I only: no CSRs or traps yet. ECALL, EBREAK and illegal
//    instructions raise trap_o for one cycle and otherwise act as no-ops.
module rv32i_core #(
    parameter [31:0] RESET_PC = 32'h0000_0000
) (
    input  wire        clk,
    input  wire        rst_n,
    // instruction memory (read data valid the cycle after the address)
    output wire [31:0] imem_addr,
    input  wire [31:0] imem_rdata,
    // data memory (read data valid the cycle after the address)
    output wire        dmem_req,
    output wire        dmem_we,
    output wire [3:0]  dmem_wstrb,
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    input  wire [31:0] dmem_rdata,
    // status
    output wire        trap_o,
    output wire        retire_o      // one instruction completed write-back this cycle
);
    `include "rv32i_defs.vh"

    // ===================================================================== IF
    reg  [31:0] pc_f;
    wire        stall_f, stall_d, flush_d, flush_e, flush_m;
    wire        redirect;
    wire [31:0] redirect_pc;
    wire [31:0] pc_next = redirect ? redirect_pc : (stall_f ? pc_f : pc_f + 32'd4);

    assign imem_addr = rst_n ? pc_next : RESET_PC;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) pc_f <= RESET_PC;
        else        pc_f <= pc_next;
    end

    // ============================================================== IF / ID
    reg [31:0] pc_d, instr_d;
    reg        valid_d;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc_d <= 32'd0; instr_d <= 32'h0000_0013; valid_d <= 1'b0;
        end else if (flush_d) begin
            valid_d <= 1'b0; instr_d <= 32'h0000_0013;
        end else if (!stall_d) begin
            pc_d <= pc_f; instr_d <= imem_rdata; valid_d <= 1'b1;
        end
    end

    // ===================================================================== ID
    wire [4:0]  rs1_d, rs2_d, rd_d;
    wire [31:0] imm_d;
    wire [3:0]  alu_op_d;
    wire [1:0]  src_a_d, wb_sel_d;
    wire [2:0]  funct3_d;
    wire        src_b_imm_d, use_rs1_d, use_rs2_d, rd_we_d;
    wire        is_load_d, is_store_d, is_branch_d, is_jal_d, is_jalr_d, is_fence_i_d, illegal_d;

    rv32i_decode u_dec (
        .instr(instr_d), .rs1(rs1_d), .rs2(rs2_d), .rd(rd_d), .imm(imm_d),
        .alu_op(alu_op_d), .src_a(src_a_d), .src_b_imm(src_b_imm_d),
        .use_rs1(use_rs1_d), .use_rs2(use_rs2_d), .rd_we(rd_we_d), .wb_sel(wb_sel_d),
        .is_load(is_load_d), .is_store(is_store_d), .is_branch(is_branch_d),
        .is_jal(is_jal_d), .is_jalr(is_jalr_d), .is_fence_i(is_fence_i_d),
        .illegal(illegal_d), .funct3(funct3_d)
    );

    // register file: 2 read ports, 1 write port, write-through to same-cycle reads
    reg  [31:0] regs [1:31];
    wire        we_w;
    wire [4:0]  rd_w;
    wire [31:0] result_w;
    wire [31:0] rf_rs1 = (rs1_d == 5'd0) ? 32'd0 :
                         (we_w && rd_w == rs1_d) ? result_w : regs[rs1_d];
    wire [31:0] rf_rs2 = (rs2_d == 5'd0) ? 32'd0 :
                         (we_w && rd_w == rs2_d) ? result_w : regs[rs2_d];
    always @(posedge clk) if (we_w) regs[rd_w] <= result_w;

    // ============================================================== ID / EX
    reg [31:0] pc_e, rs1v_e, rs2v_e, imm_e;
    reg [4:0]  rs1_e, rs2_e, rd_e;
    reg [3:0]  alu_op_e;
    reg [1:0]  src_a_e, wb_sel_e;
    reg [2:0]  funct3_e;
    reg        src_b_imm_e, rd_we_e, is_load_e, is_store_e, is_branch_e, is_jal_e, is_jalr_e;
    reg        is_fence_i_e, illegal_e, valid_e;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_e <= 1'b0; rd_we_e <= 1'b0; is_load_e <= 1'b0; is_store_e <= 1'b0;
            is_branch_e <= 1'b0; is_jal_e <= 1'b0; is_jalr_e <= 1'b0; is_fence_i_e <= 1'b0;
            illegal_e <= 1'b0;
            pc_e <= 0; rs1v_e <= 0; rs2v_e <= 0; imm_e <= 0; rs1_e <= 0; rs2_e <= 0;
            rd_e <= 0; alu_op_e <= 0; src_a_e <= 0; wb_sel_e <= 0; funct3_e <= 0;
            src_b_imm_e <= 0;
        end else if (flush_e) begin
            // insert a bubble: kill all side effects, keep datapath values
            valid_e <= 1'b0; rd_we_e <= 1'b0; is_load_e <= 1'b0; is_store_e <= 1'b0;
            is_branch_e <= 1'b0; is_jal_e <= 1'b0; is_jalr_e <= 1'b0; is_fence_i_e <= 1'b0;
            illegal_e <= 1'b0;
        end else begin
            valid_e      <= valid_d;
            pc_e         <= pc_d;
            rs1v_e       <= rf_rs1;     rs2v_e <= rf_rs2;   imm_e <= imm_d;
            rs1_e        <= use_rs1_d ? rs1_d : 5'd0;
            rs2_e        <= use_rs2_d ? rs2_d : 5'd0;
            rd_e         <= rd_d;
            alu_op_e     <= alu_op_d;   src_a_e <= src_a_d; src_b_imm_e <= src_b_imm_d;
            wb_sel_e     <= wb_sel_d;   funct3_e <= funct3_d;
            rd_we_e      <= valid_d && rd_we_d && !illegal_d;
            is_load_e    <= valid_d && is_load_d && !illegal_d;
            is_store_e   <= valid_d && is_store_d && !illegal_d;
            is_branch_e  <= valid_d && is_branch_d && !illegal_d;
            is_jal_e     <= valid_d && is_jal_d;
            is_jalr_e    <= valid_d && is_jalr_d && !illegal_d;
            is_fence_i_e <= valid_d && is_fence_i_d;
            illegal_e    <= valid_d && illegal_d;
        end
    end

    // ===================================================================== EX
    // EX/MEM and MEM/WB registers (declared here for forwarding)
    reg [31:0] alu_m, pc4_m, store_m;
    reg [4:0]  rd_m;
    reg [2:0]  funct3_m;
    reg [1:0]  wb_sel_m;
    reg        rd_we_m, is_load_m, is_store_m, valid_m, is_fence_i_m;

    // Forwarding. Invariants that keep this small:
    //  * the decoder clears rd_we for rd = x0, so no explicit x0 compare is needed;
    //  * JAL/JALR redirect from EX and flush the two younger instructions, so the
    //    instruction in EX never needs a link value (PC+4) from MEM: alu_m suffices;
    //  * a load in MEM never has a consumer in EX (the load-use stall puts a bubble
    //    there), so the MEM path needs no load qualifier.
    wire [31:0] op1 = (rd_we_m && rd_m == rs1_e) ? alu_m :
                      (we_w && rd_w == rs1_e) ? result_w : rs1v_e;
    wire [31:0] op2 = (rd_we_m && rd_m == rs2_e) ? alu_m :
                      (we_w && rd_w == rs2_e) ? result_w : rs2v_e;

    wire [31:0] alu_a = (src_a_e == 2'd1) ? pc_e : (src_a_e == 2'd2) ? 32'd0 : op1;
    wire [31:0] alu_b = src_b_imm_e ? imm_e : op2;
    wire [31:0] alu_y;
    rv32i_alu u_alu (.op(alu_op_e), .a(alu_a), .b(alu_b), .y(alu_y));

    reg take;
    always @(*) begin
        case (funct3_e)
            3'b000:  take = (op1 == op2);
            3'b001:  take = (op1 != op2);
            3'b100:  take = ($signed(op1) <  $signed(op2));
            3'b101:  take = ($signed(op1) >= $signed(op2));
            3'b110:  take = (op1 <  op2);
            3'b111:  take = (op1 >= op2);
            default: take = 1'b0;
        endcase
    end

    wire [31:0] pc4_e = pc_e + 32'd4;
    wire redirect_e = (is_branch_e && take) || is_jal_e || is_jalr_e;
    wire redirect_m = is_fence_i_m;          // older than EX, so it wins
    assign redirect    = redirect_m || redirect_e;
    assign redirect_pc = redirect_m ? pc4_m :
                         is_jalr_e  ? ((op1 + imm_e) & 32'hFFFF_FFFE) : (pc_e + imm_e);
    assign trap_o      = illegal_e;

    // hazard control
    wire load_use = is_load_e && rd_e != 5'd0 &&
                    ((use_rs1_d && rs1_d == rd_e) || (use_rs2_d && rs2_d == rd_e)) && valid_d;
    assign stall_f = load_use && !redirect;
    assign stall_d = load_use && !redirect;
    assign flush_d = redirect;
    assign flush_e = redirect || load_use;
    assign flush_m = redirect_m;             // squash the instruction in EX

    // ============================================================= EX / MEM
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            alu_m <= 0; pc4_m <= 0; store_m <= 0; rd_m <= 0; funct3_m <= 0; wb_sel_m <= 0;
            rd_we_m <= 0; is_load_m <= 0; is_store_m <= 0; valid_m <= 0; is_fence_i_m <= 0;
        end else if (flush_m) begin
            rd_we_m <= 0; is_load_m <= 0; is_store_m <= 0; valid_m <= 0; is_fence_i_m <= 0;
        end else begin
            alu_m <= alu_y; pc4_m <= pc4_e; store_m <= op2; rd_m <= rd_e;
            funct3_m <= funct3_e; wb_sel_m <= wb_sel_e;
            rd_we_m <= rd_we_e; is_load_m <= is_load_e; is_store_m <= is_store_e;
            valid_m <= valid_e; is_fence_i_m <= is_fence_i_e;
        end
    end

    // ==================================================================== MEM
    wire [1:0] boff = alu_m[1:0];
    assign dmem_req   = is_load_m || is_store_m;
    assign dmem_we    = is_store_m;
    assign dmem_addr  = {alu_m[31:2], 2'b00};
    assign dmem_wstrb = !is_store_m ? 4'b0000 :
                        (funct3_m[1:0] == 2'b00) ? (4'b0001 << boff) :
                        (funct3_m[1:0] == 2'b01) ? (4'b0011 << boff) : 4'b1111;
    assign dmem_wdata = (funct3_m[1:0] == 2'b00) ? {4{store_m[7:0]}} :
                        (funct3_m[1:0] == 2'b01) ? {2{store_m[15:0]}} : store_m;

    // ============================================================= MEM / WB
    reg [31:0] alu_w, pc4_w;
    reg [4:0]  rd_w_r;
    reg [2:0]  funct3_w;
    reg [1:0]  wb_sel_w, boff_w;
    reg        rd_we_w, valid_w;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            alu_w <= 0; pc4_w <= 0; rd_w_r <= 0; funct3_w <= 0; wb_sel_w <= 0; boff_w <= 0;
            rd_we_w <= 0; valid_w <= 0;
        end else begin
            alu_w <= alu_m; pc4_w <= pc4_m; rd_w_r <= rd_m; funct3_w <= funct3_m;
            wb_sel_w <= wb_sel_m; boff_w <= boff; rd_we_w <= rd_we_m; valid_w <= valid_m;
        end
    end

    // ===================================================================== WB
    /* verilator lint_off UNUSEDSIGNAL */  // only the low halfword is consumed
    wire [31:0] lshift = dmem_rdata >> {boff_w, 3'b000};
    /* verilator lint_on UNUSEDSIGNAL */
    reg  [31:0] load_w;
    always @(*) begin
        case (funct3_w)
            3'b000:  load_w = {{24{lshift[7]}},  lshift[7:0]};    // LB
            3'b001:  load_w = {{16{lshift[15]}}, lshift[15:0]};   // LH
            3'b100:  load_w = {24'd0, lshift[7:0]};               // LBU
            3'b101:  load_w = {16'd0, lshift[15:0]};              // LHU
            default: load_w = dmem_rdata;                         // LW
        endcase
    end
    assign result_w = (wb_sel_w == WB_MEM) ? load_w : (wb_sel_w == WB_PC4) ? pc4_w : alu_w;
    assign we_w     = rd_we_w;
    assign rd_w     = rd_w_r;
    assign retire_o = valid_w;
endmodule
