`timescale 1ns/1ps
// RV32I + AES-128 SoC.
//
//   0x0000_0000 - 0x0000_FFFF  RAM, 64 KiB (instructions and data)
//   0x1000_0000                UART
//   0x1000_1000                GPIO
//   0x1000_2000                Timer / cycle counter
//   0x1000_3000                AES-128 accelerator
//
// The core's data port is a single-cycle bus: the request is presented in the
// MEM stage and read data is returned, registered, in the next cycle. Every
// slave follows that rule, so the bus needs no wait states or handshake.
// Peripheral registers are 32 bits wide and should be accessed with LW/SW.
module soc_top #(
    parameter         MEMFILE  = "",
    parameter [15:0]  UART_DIV = 16'd434
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [31:0] gpio_in,
    output wire [31:0] gpio_out,
    output wire [31:0] gpio_oe,
    output wire        uart_tx,
    input  wire        uart_rx,
    output wire        trap,         // illegal instruction / ECALL / EBREAK seen
    output wire [3:0]  irq           // {aes_done, timer, uart_rx, 1'b0}: for a future interrupt controller
);
    // ------------------------------------------------------------------ core
    /* verilator lint_off UNUSEDSIGNAL */   // RAM uses address bits 15:2; retire is for debug
    wire [31:0] imem_addr;
    wire        retire;
    /* verilator lint_on UNUSEDSIGNAL */
    wire [31:0] imem_rdata;
    wire        dmem_req, dmem_we;
    wire [3:0]  dmem_wstrb;
    /* verilator lint_off UNUSEDSIGNAL */   // byte lanes are selected by dmem_wstrb
    wire [31:0] dmem_addr;
    /* verilator lint_on UNUSEDSIGNAL */
    wire [31:0] dmem_wdata;
    reg  [31:0] dmem_rdata;

    rv32i_core u_core (
        .clk(clk), .rst_n(rst_n),
        .imem_addr(imem_addr), .imem_rdata(imem_rdata),
        .dmem_req(dmem_req), .dmem_we(dmem_we), .dmem_wstrb(dmem_wstrb),
        .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
        .trap_o(trap), .retire_o(retire)
    );

    // ---------------------------------------------------------- address decode
    localparam [2:0] S_NONE = 3'd0, S_RAM = 3'd1, S_UART = 3'd2, S_GPIO = 3'd3,
                     S_TIMER = 3'd4, S_AES = 3'd5;
    reg [2:0] slave;
    always @(*) begin
        slave = S_NONE;
        if (dmem_addr[31:16] == 16'h0000) slave = S_RAM;
        case (dmem_addr[31:12])
            20'h10000: slave = S_UART;
            20'h10001: slave = S_GPIO;
            20'h10002: slave = S_TIMER;
            20'h10003: slave = S_AES;
            default: ;
        endcase
    end
    wire sel_ram   = dmem_req && slave == S_RAM;
    wire sel_uart  = dmem_req && slave == S_UART;
    wire sel_gpio  = dmem_req && slave == S_GPIO;
    wire sel_timer = dmem_req && slave == S_TIMER;
    wire sel_aes   = dmem_req && slave == S_AES;

    // read-data return path: select by the slave addressed in the previous cycle
    reg  [2:0]  rslave;
    wire [31:0] ram_rdata, uart_rdata, gpio_rdata, timer_rdata, aes_rdata;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) rslave <= S_NONE;
        else        rslave <= (dmem_req && !dmem_we) ? slave : S_NONE;
    always @(*) begin
        case (rslave)
            S_RAM:   dmem_rdata = ram_rdata;
            S_UART:  dmem_rdata = uart_rdata;
            S_GPIO:  dmem_rdata = gpio_rdata;
            S_TIMER: dmem_rdata = timer_rdata;
            S_AES:   dmem_rdata = aes_rdata;
            default: dmem_rdata = 32'd0;
        endcase
    end

    assign irq[0] = 1'b0;

    // ---------------------------------------------------------------- slaves
    soc_ram #(.WORDS(16384), .MEMFILE(MEMFILE)) u_ram (
        .clk(clk), .i_addr(imem_addr[15:2]), .i_rdata(imem_rdata),
        .d_en(sel_ram), .d_wstrb(dmem_we ? dmem_wstrb : 4'b0000), .d_addr(dmem_addr[15:2]),
        .d_wdata(dmem_wdata), .d_rdata(ram_rdata)
    );

    uart #(.DEFAULT_DIV(UART_DIV)) u_uart (
        .clk(clk), .rst_n(rst_n), .sel(sel_uart), .we(dmem_we), .addr(dmem_addr[7:2]),
        .wdata(dmem_wdata), .rdata(uart_rdata), .tx(uart_tx), .rx(uart_rx), .irq(irq[1])
    );

    gpio u_gpio (
        .clk(clk), .rst_n(rst_n), .sel(sel_gpio), .we(dmem_we), .addr(dmem_addr[7:2]),
        .wdata(dmem_wdata), .rdata(gpio_rdata),
        .gpio_in(gpio_in), .gpio_out(gpio_out), .gpio_oe(gpio_oe)
    );

    timer u_timer (
        .clk(clk), .rst_n(rst_n), .sel(sel_timer), .we(dmem_we), .addr(dmem_addr[7:2]),
        .wdata(dmem_wdata), .rdata(timer_rdata), .irq(irq[2])
    );

    aes_periph u_aes (
        .clk(clk), .rst_n(rst_n), .sel(sel_aes), .we(dmem_we), .addr(dmem_addr[7:2]),
        .wdata(dmem_wdata), .rdata(aes_rdata), .irq(irq[3])
    );
endmodule
